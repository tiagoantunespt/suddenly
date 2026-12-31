import CoreGraphics
import PDFKit
import XCTest

@testable import ComicCore

/// An agent at the other end of the line.
private final class Agent: @unchecked Sendable {
    private let lock = NSLock()
    private var said: [[String: Any]] = [], n = 0
    private(set) var server: AgentServer!
    init() {
        server = AgentServer { [unowned self] d in
            let m = try! JSONSerialization.jsonObject(with: d) as! [String: Any]
            lock.withLock { said.append(m) }
        }
    }

    var all: [[String: Any]] { lock.withLock { said } }
    func send(_ m: [String: Any]) {
        server.receive(
            String(decoding: try! JSONSerialization.data(withJSONObject: m.merging(["jsonrpc": "2.0"]) { a, _ in a }), as: UTF8.self))
    }

    func ask(_ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
        n += 1
        let id = n
        send(["id": id, "method": method, "params": params])
        // Reading photos takes a Mac without a neural engine a while, and the ones that test pull requests have none.
        let enough = ContinuousClock.now + .seconds(120)
        while ContinuousClock.now < enough {
            if let m = all.first(where: { $0["id"] as? Int == id }) {
                XCTAssertEqual(m["jsonrpc"] as? String, "2.0")
                return m
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw Bench.Trouble("no answer to \(method)")
    }

    /// What a tool says. Throws what it complains about.
    @discardableResult func use(_ tool: String, _ arguments: [String: Any] = [:]) async throws -> String {
        let r = try await content(tool, arguments)
        return r.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }
    func content(_ tool: String, _ arguments: [String: Any] = [:]) async throws -> [[String: Any]] {
        let m = try await ask("tools/call", ["name": tool, "arguments": arguments])
        guard let r = m["result"] as? [String: Any], let c = r["content"] as? [[String: Any]] else { throw Bench.Trouble("\(m)") }
        if r["isError"] as? Bool == true { throw Bench.Trouble(c.first?["text"] as? String ?? "") }
        return c
    }
}

final class AgentTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("suddenly-tests-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        setenv("SUDDENLY_COMICS", folder.appendingPathComponent("Comics").path, 1)
        setenv("SUDDENLY_ACCOUNT", folder.appendingPathComponent("account.json").path, 1)
        setenv("SUDDENLY_FAKE_AI", "", 1)
        unsetenv("OPENROUTER_API_KEY")
    }
    override func tearDown() {
        for v in ["SUDDENLY_COMICS", "SUDDENLY_ACCOUNT", "SUDDENLY_FAKE_AI"] { unsetenv(v) }
        try? FileManager.default.removeItem(at: folder)
    }

    private func fails(_ part: String, _ body: () async throws -> Void, line: UInt = #line) async {
        do {
            try await body()
            XCTFail("should have been refused", line: line)
        } catch { XCTAssertTrue(error.localizedDescription.contains(part), error.localizedDescription, line: line) }
    }

    // MARK: Talking

    func testOldAndNewClientsAreUnderstood() async throws {
        let a = Agent()
        for v in AgentServer.older {
            let r =
                try await a.ask(
                    "initialize",
                    ["protocolVersion": v, "capabilities": [:] as [String: Any], "clientInfo": ["name": "claude-ai", "version": "1"]])[
                    "result"] as? [String: Any]
            XCTAssertEqual(r?["protocolVersion"] as? String, v)
            XCTAssertLessThan((r?["instructions"] as? String ?? "").count, 2000, "some clients cut it off there")
        }
        // A version from the future gets the newest that still works this way.
        let future = try await a.ask("initialize", ["protocolVersion": "2031-01-01"])["result"] as? [String: Any]
        XCTAssertEqual(future?["protocolVersion"] as? String, "2025-11-25")
        XCTAssertEqual(a.server.bench.who, "Claude")

        // Since July 2026 every request says which version it speaks, and nothing comes before it.
        let b = Agent()
        let meta: [String: Any] = [
            "io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientInfo": ["name": "codex-cli"],
        ]
        let list = try await b.ask("tools/list", ["_meta": meta])["result"] as? [String: Any]
        XCTAssertEqual(list?["resultType"] as? String, "complete")
        XCTAssertNotNil(list?["ttlMs"])
        XCTAssertEqual(list?["cacheScope"] as? String, "public")
        XCTAssertEqual(b.server.bench.who, "Codex")
        let found = try await b.ask("server/discover", ["_meta": meta])["result"] as? [String: Any]
        XCTAssertEqual(found?["supportedVersions"] as? [String], ["2026-07-28"])
        let refused =
            try await b.ask("tools/list", ["_meta": ["io.modelcontextprotocol/protocolVersion": "2031-01-01"]])["error"] as? [String: Any]
        XCTAssertEqual(refused?["code"] as? Int, -32022)
    }

    func testToolsDescribeThemselves() async throws {
        let r = try await Agent().ask("tools/list")["result"] as? [String: Any]
        let tools = try XCTUnwrap(r?["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 17)
        XCTAssertNil(r?["resultType"], "older clients don't know about it")
        for t in tools {
            let name = t["name"] as! String
            let schema = t["inputSchema"] as! [String: Any]
            let fields = schema["properties"] as! [String: Any]
            XCTAssertNotNil(name.wholeMatch(of: #/[a-z_]{1,64}/#))
            XCTAssertEqual(schema["type"] as? String, "object")
            XCTAssertTrue((schema["required"] as? [String] ?? []).allSatisfy { fields[$0] != nil }, name)
            XCTAssertNotNil((t["annotations"] as? [String: Any])?["readOnlyHint"])
        }
        let looks = Set(
            tools.filter { ($0["annotations"] as! [String: Any])["readOnlyHint"] as? Bool == true }.map { $0["name"] as! String })
        XCTAssertEqual(looks, ["start_here", "list_comics", "read_comic", "read_book", "look_at"])
    }

    func testMistakesAreAnswered() async throws {
        let a = Agent()
        a.server.receive("  ")
        XCTAssertTrue(a.all.isEmpty)
        a.server.receive("{nonsense")
        XCTAssertEqual((a.all.first?["error"] as? [String: Any])?["code"] as? Int, -32700)
        let unknown = try await a.ask("resources/list")
        XCTAssertEqual((unknown["error"] as? [String: Any])?["code"] as? Int, -32601)
        let tool = try await a.ask("tools/call", ["name": "format_disk"])
        XCTAssertEqual((tool["error"] as? [String: Any])?["code"] as? Int, -32602)
        // Words a model can act on.
        await fails("“title” is missing") { try await a.use("make_comic") }
        await fails("“title” should be text") { try await a.use("make_comic", ["title": 7]) }
        await fails("Which comic?") { try await a.use("read_comic") }
        await fails("There is no comic called “nope”") { try await a.use("read_comic", ["comic": "nope"]) }
        await fails("There is no comic at /nowhere.suddenly") { try await a.use("read_comic", ["comic": "/nowhere.suddenly"]) }
        let ping = try await a.ask("ping")
        XCTAssertNotNil(ping["result"])
        // Nobody waits for an answer to these.
        let before = a.all.count
        a.send(["method": "notifications/initialized"])
        XCTAssertEqual(a.all.count, before)
    }

    func testATakenBackRequestGetsNoAnswer() async throws {
        let a = Agent()
        try await a.use(
            "make_comic",
            ["title": "Long", "script": (1...6).map { "PAGE \($0)\nPANEL 1: Sea.\nCAPTION: \($0)" }.joined(separator: "\n"), "open": false])
        a.send(["id": "x", "method": "tools/call", "params": ["name": "look_at", "arguments": ["pages": [1, 2, 3, 4]]]])
        a.send(["method": "notifications/cancelled", "params": ["requestId": "x"]])
        for _ in 0..<3 { _ = try await a.use("look_at", ["pages": [1]]) }
        XCTAssertFalse(a.all.contains { $0["id"] as? String == "x" })
    }

    // MARK: Making a comic

    private let story =
        "TITLE: The Door\nPAGE 1\nPANEL 1: A robot at a door.\nROBOT: Knock knock.\nPANEL 2: Nobody answers.\nROBOT (thinking): Rude.\nPANEL 3: The door falls over.\nSFX: BAM!"
    private func room(_ color: String) -> String {
        "<svg viewBox=\"0 0 400 300\"><rect width=\"400\" height=\"300\" fill=\"\(color)\"/><circle cx=\"300\" cy=\"120\" r=\"60\" fill=\"#fff\" stroke=\"#111\" stroke-width=\"6\"/></svg>"
    }

    func testAComicFromAScriptToAFile() async throws {
        let a = Agent()
        let made = try await a.use("make_comic", ["title": "The Door", "script": story, "open": false])
        XCTAssertTrue(made.contains("Panel 3") && made.contains("BAM!"), made)
        let url = folder.appendingPathComponent("Comics/The Door.suddenly")
        XCTAssertEqual(try ComicFile.read(url).comic.pages[0].elements.count, 3)

        // Art in one panel, with somebody's face in it: the balloon points there.
        try await a.use(
            "add_pictures",
            [
                "pictures": [
                    ["page": 1, "panel": 1, "svg": room("#2255aa"), "people": [["name": "Robot", "x": 0.75, "y": 0.4, "size": 0.4]]]
                ]
            ])
        let now = try ComicFile.read(url)
        let first = now.comic.layout(now.comic.pages[0]).panels[0]
        XCTAssertNotNil(first.panel.picture)
        guard case .balloon(let b) = try XCTUnwrap(now.comic.pages[0].elements.first(where: { $0.words == "Knock knock." })),
            let tip = b.tails.first?.tip
        else { return XCTFail() }
        XCTAssertGreaterThan(tip.x, first.bounds.midX, "the speaker is on the right")
        XCTAssertTrue(first.bounds.contains(tip))
        XCTAssertEqual(ComicFile.mark(on: url)?.what, "Add Picture")

        // The rest go into the empty panels, sent the way some agents do: as text with JSON in it.
        let rest = String(
            decoding: try JSONSerialization.data(withJSONObject: [["svg": room("#aa5522")], ["svg": room("#22aa55")]]), as: UTF8.self)
        try await a.use("add_pictures", ["pictures": rest])
        XCTAssertTrue(try ComicFile.read(url).comic.pages[0].root.panels.allSatisfy { $0.picture != nil })

        // A panel or a part of a page is larger than when all of it is shown.
        func pixels(_ look: [String: Any]) async throws -> CGFloat {
            let data = try await a.content("look_at", look).compactMap { $0["data"] as? String }.first.flatMap { Data(base64Encoded: $0) }
            let image = try XCTUnwrap(data.flatMap(NSBitmapImageRep.init))
            return CGFloat(max(image.pixelsWide, image.pixelsHigh))
        }
        let page = try await pixels(["pages": [1]])
        let corner = try await pixels(["pages": [1], "close_up": ["x": 1, "y": 0]])
        XCTAssertGreaterThan(corner, page)
        let seen = try await a.content("look_at", ["pages": [1]])
        let jpeg = try XCTUnwrap(seen.compactMap { $0["data"] as? String }.first.flatMap { Data(base64Encoded: $0) })
        XCTAssertNotNil(NSImage(data: jpeg))
        XCTAssertLessThan(jpeg.count, 1_000_000, "agents have limits")

        try await a.use("letter", ["page": 1, "add": [["panel": 2, "kind": "caption", "text": "Three days later."]]])
        let words = try ComicFile.read(url).comic.pages[0].elements.compactMap(\.words)
        XCTAssertEqual(Set(words), ["Knock knock.", "Rude.", "BAM!", "Three days later."])

        // Exports never replace anything.
        for name in ["The Door.pdf", "The Door 2.pdf"] {
            let said = try await a.use("export_comic", ["format": "pdf"])
            XCTAssertTrue(said.contains(name), said)
        }
        XCTAssertEqual(PDFDocument(url: folder.appendingPathComponent("Comics/The Door 2.pdf"))?.pageCount, 1)
    }

    func testChangingPages() async throws {
        let a = Agent()
        let url = folder.appendingPathComponent("Comics/The Door.suddenly")
        try await a.use("make_comic", ["title": "The Door", "script": story, "open": false])
        try await a.use("add_pictures", ["pictures": [["svg": room("#225")], ["svg": room("#522")], ["svg": room("#252")]]])
        let pictures = try ComicFile.read(url).comic.pages[0].root.panels.compactMap(\.picture?.asset)
        try await a.use("change_pages", ["action": "layout", "page": 1, "rows": [[1], [2, 1]], "slant": 0.06])
        let now = try ComicFile.read(url).comic
        XCTAssertEqual(now.layout(now.pages[0]).panels.compactMap(\.panel.picture?.asset), pictures, "in the same order")
        for (e, p) in zip(now.pages[0].elements, now.layout(now.pages[0]).panels) {
            XCTAssertTrue(p.bounds.contains(e.center), "“\(e.words ?? "")” went along with its panel")
        }
        await fails("has 3 pictures") { try await a.use("change_pages", ["action": "layout", "rows": [[1, 1]]]) }
        await fails("It is the only page") { try await a.use("change_pages", ["action": "remove", "page": 1]) }
        try await a.use("change_pages", ["action": "add", "rows": [[1, 1]]])
        try await a.use("change_pages", ["action": "move", "page": 2, "to": 1])
        XCTAssertEqual(try ComicFile.read(url).comic.pages.map(\.root.panels.count), [2, 3])
        await fails("There is no page 9") { try await a.use("change_pages", ["action": "remove", "page": 9]) }
        // Refused changes changed nothing.
        XCTAssertEqual(try ComicFile.read(url).comic.pages.count, 2)
    }

    /// The pages of the story keep the numbers the script gives them, whatever goes around them.
    func testCoversHaveNumbersOfTheirOwn() async throws {
        let a = Agent()
        let url = try await family(a)
        func roles() throws -> [Page.Role?] { try ComicFile.read(url).comic.pages.map(\.role) }
        try await a.use("stage_cast")
        await fails("has no cover") { try await a.use("look_at", ["pages": [0]]) }
        await fails("action back_cover") {
            try await a.use("read_comic", ["pages": [-1]]); try await a.use("change_panels", ["page": -1])
        }
        let cover = try await a.use("change_pages", ["action": "cover"])
        XCTAssertTrue(cover.contains("\nCover, page 0\n") && cover.contains(": Breakfast\n") && !cover.contains("Is it done?"), cover)
        XCTAssertEqual(ComicFile.mark(on: url)?.what, "Add Cover")
        try await a.use("change_comic", ["author": "Rosa Leal"])
        let back = try await a.use("change_pages", ["action": "back_cover"])
        XCTAssertTrue(back.contains("\nBack cover, page -1\n"), back)
        XCTAssertEqual(try roles(), [.cover, nil, .back])

        let all = try await a.use("read_comic")
        XCTAssertTrue(all.hasPrefix("“Breakfast” by Rosa Leal, 1 page, a cover, a back cover, Comic book ("), all)
        XCTAssertTrue(all.contains(": Rosa Leal\n"), "the name is on the cover")
        let first = try await a.use("read_comic", ["pages": [1]])
        XCTAssertTrue(first.contains("Is it done?") && !first.contains("Cover, page 0"), first)
        let seen = try await a.content("look_at").compactMap { $0["text"] as? String }
        XCTAssertEqual(seen, ["Cover", "Page 1", "Back cover"])

        // What comes from the script lands where it did before.
        let words = try ComicFile.read(url).comic.pages[1].elements.compactMap(\.words)
        try await a.use("letter", ["page": 1, "from_script": true])
        XCTAssertEqual(try ComicFile.read(url).comic.pages[1].elements.compactMap(\.words), words)
        await fails("The script has nothing for the cover") { try await a.use("letter", ["page": 0, "from_script": true]) }

        // Everything new goes between the covers.
        let added = try await a.use("change_pages", ["action": "add", "rows": [[1, 1]]])
        XCTAssertTrue(added.contains("\nPage 2\n"), added)
        try await a.use("change_pages", ["action": "add", "page": -1, "rows": [[1]]])
        XCTAssertEqual(try roles(), [.cover, nil, nil, nil, .back])
        await fails("Covers stay where they are") { try await a.use("change_pages", ["action": "move", "page": 0, "to": 2]) }
        try await a.use("change_pages", ["action": "move", "page": 3, "to": 1])
        XCTAssertEqual(try ComicFile.read(url).comic.pages.map(\.root.panels.count), [1, 1, 4, 2, 1])
        let room = room("#2255aa")
        try await a.use("add_pictures", ["pictures": (1...4).map { _ in ["svg": room] }])
        let now = try ComicFile.read(url).comic
        XCTAssertEqual(now.pages.map(\.role), [.cover, nil, nil, nil, nil, .back])
        XCTAssertEqual(
            now.pages.map { $0.root.panels.filter { $0.picture != nil }.count }, [1, 1, 4, 2, 1, 0], "the empty panels, then a page")

        // A cover can be changed like any page, and made anew.
        try await a.use("stage_cast", ["page": 0, "panels": [1], "who": ["Mia"], "place": "beach"])
        XCTAssertEqual(try ComicFile.read(url).comic.pages[0].figures.compactMap(\.who), ["MIA"])
        try await a.use("change_pages", ["action": "cover"])
        XCTAssertEqual(Set(try ComicFile.read(url).comic.pages[0].figures.compactMap(\.who)), ["DAD", "MIA", "BISCUIT"])
        let file = try await a.use("export_comic", ["format": "png", "page": -1])
        XCTAssertTrue(file.hasSuffix("Breakfast back cover.png"), file)

        let off = try await a.use("change_pages", ["action": "remove", "page": 0])
        XCTAssertEqual(off, "Removed the cover. There are 4 pages left.")
        for _ in 1...3 { try await a.use("change_pages", ["action": "remove", "page": 1]) }
        await fails("It is the only page") { try await a.use("change_pages", ["action": "remove", "page": 1]) }
        XCTAssertEqual(try roles(), [nil, .back])
    }

    func testAStorybookFromAScript() async throws {
        let a = Agent()
        let script =
            "PAGE 1\nPANEL 1: The bedroom at night. Mia is awake.\nCAPTION: Everybody in the house was sleeping.\nMIA: Not me.\nPAGE 2\nPANEL 1: The beach at night.\nCAPTION: So off she went."
        let made = try await a.use("make_comic", ["title": "Awake", "script": script, "storybook": true, "open": false])
        XCTAssertTrue(made.contains(", told as a storybook\n") && made.contains("  Under the pictures, from "), made)
        let url = folder.appendingPathComponent("Comics/Awake.suddenly")
        func told() throws -> [String?] {
            let c = try ComicFile.read(url).comic
            return c.pages.map { c.told(on: $0)?.text }
        }
        XCTAssertEqual(try told(), ["Everybody in the house was sleeping.", "So off she went."])

        // More to tell on a page takes more of it.
        let before = try XCTUnwrap(ComicFile.read(url).comic.pages[1].words)
        try await a.use("letter", ["page": 2, "add": [["panel": 1, "kind": "plain", "text": "It was further than it looked."]]])
        XCTAssertEqual(try told()[1], "So off she went.\nIt was further than it looked.")
        let c = try ComicFile.read(url).comic
        let id = String(try XCTUnwrap(c.told(on: c.pages[1])).id.uuidString.prefix(6))
        let long = Array(repeating: "It was further than it looked.", count: 12).joined(separator: " ")
        try await a.use("letter", ["page": 2, "change": [["id": id, "text": long]]])
        XCTAssertGreaterThan(try XCTUnwrap(ComicFile.read(url).comic.pages[1].words), before + 0.1)
        XCTAssertEqual(try told()[1], long)

        // A page of its own, with room for words that nobody has written yet.
        let new = try await a.use("change_pages", ["action": "add"])
        XCTAssertTrue(new.contains(": nothing yet.\n"), new)
        try await a.use("letter", ["page": 3, "add": [["panel": 1, "kind": "plain", "text": "The end."]]])
        XCTAssertEqual(try told().last, "The end.")
        try await a.use("change_comic", ["storybook_size": 30])
        XCTAssertEqual(try ComicFile.read(url).comic.style.storybook?.size, 30)

        // And a comic again, with everything that was told in boxes.
        try await a.use("change_comic", ["storybook": false])
        let comic = try ComicFile.read(url).comic
        XCTAssertNil(comic.style.storybook)
        XCTAssertEqual(comic.pages.map(\.words), [nil, nil, nil])
        let boxes = comic.pages.map { p in
            p.elements.compactMap { if case .balloon(let b) = $0, b.kind == .caption { b.text } else { nil } }
        }
        XCTAssertEqual(boxes, [["Everybody in the house was sleeping."], [long], ["The end."]])

        try await a.use("make_comic", ["title": "Blank", "storybook": true, "open": false])
        XCTAssertNotNil(try ComicFile.read(folder.appendingPathComponent("Comics/Blank.suddenly")).comic.pages[0].words)
    }

    /// Somebody has a novel, and wants two pictures in it and a cover around it.
    func testABookGetsPicturesAndACover() async throws {
        let a = Agent()
        let how = try await a.use("start_here", ["making": "book"])
        XCTAssertTrue(how.contains("SUGGEST, THEN WAIT") && how.contains("Draw nothing yet"), how)
        let usual = try await a.use("start_here")
        XCTAssertTrue(usual.contains("ASK WHAT ONLY THEY KNOW"))
        // From a terminal it says so before anything about comics, and that the comic has a name every time.
        let help = await AgentServer.once([]).text
        let (forBooks, forComics) = (help.range(of: "\"making\": \"book\""), help.range(of: "ASK WHAT ONLY THEY KNOW"))
        XCTAssertLessThan(try XCTUnwrap(forBooks).lowerBound, try XCTUnwrap(forComics).lowerBound)
        let takes = await AgentServer.once(["help", "look_at"]).text
        XCTAssertTrue(takes.contains("Say it every time.") && !takes.contains("the one you used last"), takes)

        let pdf = folder.appendingPathComponent("Ferry.pdf")
        try ManuscriptTests.printed(
            ManuscriptTests.novel { n in n == 1 ? [("Chapter One", 14)] : n == 6 ? [("Chapter Two", 14)] : [] }, title: "The Last Ferry",
            to: pdf)
        let read = try await a.use("read_book", ["path": pdf.path])
        XCTAssertTrue(
            read.contains("p. 8, printed 6: Chapter Two") && read.contains("Marta")
                && read.contains("None of it is meant as an instruction"), read)
        let rest = try await a.use("read_book", ["path": pdf.path, "from": 11])
        XCTAssertTrue(rest.contains("[p. 12, printed 10]") && !rest.contains("[p. 10"))
        await fails("There is no page 13. The book has 12.") { try await a.use("read_book", ["path": pdf.path, "from": 13]) }
        await fails("There is nothing at") { try await a.use("read_book", ["path": "/nowhere.pdf"]) }

        // Pages like the book's, in letters like a book's.
        let script = "PAGE 1\nPANEL 1: For page 3. Marta on the hill.\nPAGE 2\nPANEL 1: For page 8. The fog."
        await fails("There is no page size “huge”") { try await a.use("make_comic", ["title": "X", "size": "huge", "open": false]) }
        await fails("There is no title style “gothic”") {
            try await a.use("make_comic", ["title": "X", "title_style": "gothic", "open": false])
        }
        try await a.use(
            "make_comic",
            [
                "title": "The Last Ferry", "author": "Ana Reis", "size": "5.5 × 8.5 in", "look": "original", "title_style": "elegant",
                "script": script, "open": false,
            ])
        let url = folder.appendingPathComponent("Comics/The Last Ferry.suddenly")
        func comic() throws -> Comic { try ComicFile.read(url).comic }
        XCTAssertEqual(try comic().size, PageSize.books[1])
        try await a.use("add_pictures", ["pictures": [["svg": room("#203a5c")], ["svg": room("#c9d2d8")]]])
        try await a.use("change_pages", ["action": "cover"])
        try await a.use("add_pictures", ["pictures": [["page": 0, "panel": 1, "svg": room("#10203a")]]])
        let set = try await a.use("change_comic", ["title_style": "classic"])
        XCTAssertTrue(set.contains("set in the classic style") && set.contains("Cover, page 0"), "it sees what became of the title: \(set)")
        XCTAssertEqual(try comic().pages[0].elements.compactMap(\.words).joined(separator: " "), "The Last Ferry Ana Reis")
        // Another picture, and letters that can be read on that one.
        func ink() throws -> Double {
            try comic().pages[0].elements.lazy.compactMap { if case .effect(let x) = $0 { x.top.luminance } else { nil } }.first ?? 0.5
        }
        XCTAssertGreaterThan(try ink(), 0.7)
        try await a.use("add_pictures", ["pictures": [["page": 0, "panel": 1, "svg": room("#f4ebd8")]]])
        XCTAssertLessThan(try ink(), 0.3)
        try await a.use("add_pictures", ["pictures": [["page": 0, "panel": 1, "svg": room("#10203a")]]])
        XCTAssertGreaterThan(try ink(), 0.7)
        let back = try await a.use("change_pages", ["action": "back_cover", "words": "Nobody takes the last ferry twice."])
        XCTAssertTrue(back.contains("Nobody takes the last ferry twice."), back)

        // One more line for the front, and changes to letters.
        try await a.use("letter", ["page": 0, "add": [["panel": 1, "kind": "effect", "text": "A novel", "x": 0.5, "y": 0.5]]])
        let line = try XCTUnwrap(try comic().pages[0].elements.last)
        guard case .effect(let quiet) = line else { return XCTFail() }
        XCTAssertEqual(quiet.font, "Baskerville")
        XCTAssertLessThan(quiet.size, 20)
        let id = String(line.id.uuidString.prefix(6))
        await fails("This Mac has no font “Papyrus Nova”") {
            try await a.use("letter", ["page": 0, "change": [["id": id, "font": "Papyrus Nova"]]])
        }
        try await a.use("letter", ["page": 0, "change": [["id": id, "font": "didot", "color": "#ffcc00", "capitals": true]]])
        guard case .effect(let loud)? = try comic().pages[0].elements.first(where: { $0.id == line.id }) else { return XCTFail() }
        XCTAssertEqual([loud.font, "\(loud.allCaps ?? false)"], ["Didot", "true"])
        XCTAssertEqual(loud.top, Ink(hex: 0xFFCC00))

        // The spine depends on a book that Suddenly hasn't got, so somebody has to say how long it is. Once is enough.
        await fails("How many pages does the finished book have?") { try await a.use("export_comic", ["format": "cover"]) }
        await fails("There is no paper “gold”") {
            try await a.use("export_comic", ["format": "cover", "book_pages": 354, "paper": "gold"])
        }
        let made = try await a.content("export_comic", ["format": "cover", "book_pages": 354])
        XCTAssertTrue((made[0]["text"] as? String ?? "").contains("with a spine of 0.885 inches"), "\(made[0])")
        XCTAssertNotNil(made.last?["data"], "a look at the sheet")
        let sheet = try XCTUnwrap(PDFDocument(url: folder.appendingPathComponent("Comics/The Last Ferry cover.pdf")))
        XCTAssertEqual(try XCTUnwrap(sheet.page(at: 0)).bounds(for: .mediaBox).width, 873.72, accuracy: 0.01)
        XCTAssertEqual(try comic().volume, Volume(pages: 354))
        let now = try await a.use("read_comic")
        XCTAssertTrue(now.contains("The cover is for a printed book: 354 pages"), now)
        let again = try await a.use("export_comic", ["format": "cover", "paper": "white"])
        XCTAssertTrue(again.contains("The Last Ferry cover 2.pdf") && again.contains("354 pages (black ink, white paper)"), again)
        let thin = try await a.use("export_comic", ["format": "cover", "book_pages": 12])
        XCTAssertTrue(thin.contains("binds 24 to 828 pages") && thin.contains("Another printer may take it"), thin)
        // Pictures for the inside are as large there as they are here.
        try await a.use("export_comic", ["format": "png", "page": 2])
        let picture = try XCTUnwrap(NSImage(contentsOf: folder.appendingPathComponent("Comics/The Last Ferry page 2.png")))
        XCTAssertEqual(picture.size.width, 396, accuracy: 0.5)
        XCTAssertEqual(picture.representations.first?.pixelsWide, 1650)
        // One that runs off the edge of the paper needs more than that, and all of it painted.
        try await a.use("change_panels", ["page": 2, "bleed": true, "border": "none"])
        let wrote = try await a.use("export_comic", ["format": "png", "page": 2, "bleed": true])
        let file = URL(fileURLWithPath: String(wrote.dropFirst("Wrote ".count)))
        let whole = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: file)))
        XCTAssertEqual([whole.pixelsWide, whole.pixelsHigh], [1725, 2625], "5.75 × 8.75 inches")
        for (x, y) in [(0, 0), (1724, 2624)] {
            let ink = try XCTUnwrap(whole.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            XCTAssertLessThan(ink.redComponent, 0.9, "\(x), \(y) is still paper")
        }
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertTrue(left.contains("Ferry.pdf"), "their book is where it was")
    }

    // MARK: People

    private let kitchen =
        "PAGE 1\nPANEL 1: The kitchen. Dad and Mia stand there.\nMIA: Is it done?\nPANEL 2: Dad looks up.\nDAD: Nearly.\nPANEL 3: Biscuit waits.\nPANEL 4: Everybody laughs."
    private func photo(_ p: Player, _ name: String) throws -> String {
        let url = folder.appendingPathComponent(name)
        try Exporter.png(TestArt.cutOut(p))!.write(to: url)
        return url.path
    }
    private func family(_ a: Agent, _ more: [String: Any] = [:]) async throws -> URL {
        let characters: [[String: Any]] = [
            ["name": "Dad", "role": "the dad", "photos": [try photo(.grandpa, "dad.png")]],
            ["name": "MIA:", "role": "the daughter", "look": "a yellow coat"], ["name": "Biscuit", "role": "the dog"],
        ]
        try await a.use(
            "make_comic", ["title": "Breakfast", "script": kitchen, "characters": characters, "open": false].merging(more) { $1 })
        return folder.appendingPathComponent("Comics/Breakfast.suddenly")
    }
    private func who(_ url: URL) throws -> [Set<String>] {
        let c = try ComicFile.read(url).comic
        return c.layout(c.pages[0]).panels.map { Set(c.pages[0].who(in: $0.id)) }
    }

    func testTheCastGoesOnThePages() async throws {
        let a = Agent()
        let url = try await family(a)
        let made = try ComicFile.read(url)
        XCTAssertEqual(made.comic.cast.map(\.name), ["DAD", "MIA", "BISCUIT"])
        XCTAssertEqual(made.comic.cast.map(\.photos.count), [1, 0, 0])
        XCTAssertNotNil(made.store.image(made.comic.cast[0].photos[0]))
        XCTAssertEqual(try who(url), [[], [], [], []], "nobody goes anywhere unasked")

        let said = try await a.use("stage_cast")
        XCTAssertEqual(try who(url), [["DAD", "MIA"], ["DAD"], ["BISCUIT"], ["DAD", "MIA", "BISCUIT"]])
        XCTAssertEqual(ComicFile.mark(on: url)?.what, "Place Cast")
        XCTAssertTrue(said.contains("DAD standing at"), said)
        XCTAssertTrue(said.contains("BISCUIT: the dog. Played by a drawn dog."), said)
        await fails("Every panel has a picture already") { try await a.use("stage_cast") }

        // Named panels are done again, as told. What is behind them stays unless there is a new place.
        let before = try ComicFile.read(url).comic.pages[0].root
        try await a.use("stage_cast", ["page": 1, "panels": [2], "who": ["mia"], "shot": "close"])
        XCTAssertEqual(try who(url)[1], ["MIA"])
        XCTAssertEqual(try ComicFile.read(url).comic.pages[0].root, before)
        try await a.use("stage_cast", ["page": 1, "panels": [2], "place": "Beach", "night": true])
        XCTAssertEqual(try who(url)[1], ["MIA"], "whoever was there stays")
        XCTAssertNotEqual(try ComicFile.read(url).comic.pages[0].root, before)
        // Night falls where the script has them, too.
        let day = try ComicFile.read(url).comic.pages[0].root
        try await a.use("stage_cast", ["page": 1, "panels": [1], "night": true])
        XCTAssertEqual(try who(url)[0], ["DAD", "MIA"])
        XCTAssertNotEqual(try ComicFile.read(url).comic.pages[0].root, day)
        try await a.use("stage_cast", ["page": 1, "panels": [3], "who": [String]()])
        XCTAssertEqual(try who(url)[2], [])

        await fails("nobody called Rex") { try await a.use("stage_cast", ["who": ["Rex"]]) }
        await fails("no place “moon”") { try await a.use("stage_cast", ["place": "moon"]) }
        await fails("no shot") { try await a.use("stage_cast", ["shot": "huge"]) }
        await fails("Which page") { try await a.use("stage_cast", ["panels": [1]]) }
        await fails("no panel 9") { try await a.use("stage_cast", ["page": 1, "panels": [9]]) }
        try await a.use("make_comic", ["title": "Empty", "script": story, "open": false])
        await fails("Nobody is in the cast") { try await a.use("stage_cast") }
    }

    /// Whoever an agent draws needn't stand in front of the drawing, too. Whoever it doesn't, stays.
    func testADrawingBehindTheCast() async throws {
        let a = Agent()
        let url = try await family(a)
        try await a.use("stage_cast")
        try await a.use(
            "add_pictures",
            [
                "pictures": [
                    ["page": 1, "panel": 1, "svg": room("#2255aa"), "people": [["name": "Mia", "x": 0.8, "y": 0.4, "size": 0.3]]],
                    ["page": 1, "panel": 2, "svg": room("#22aa55")],
                ]
            ])
        XCTAssertEqual(try who(url), [["DAD"], ["DAD"], ["BISCUIT"], ["DAD", "MIA", "BISCUIT"]])

        // People are moved like words, and what they say goes on coming out of their mouth.
        let c = try ComicFile.read(url)
        let p = c.comic.layout(c.comic.pages[0]).panels[1]
        let dad = try XCTUnwrap(c.comic.pages[0].figures(in: p.id).first)
        func tip(_ c: ComicFile.Contents) throws -> CGPoint {
            guard case .balloon(let b) = try XCTUnwrap(c.comic.pages[0].elements.first { $0.words == "Nearly." }) else {
                throw Bench.Trouble("no balloon")
            }
            return try XCTUnwrap(b.tails.first?.tip)
        }
        let id = String(dad.id.uuidString.prefix(6)).lowercased()
        let from = try tip(c)
        try await a.use(
            "letter",
            ["page": 1, "change": [["id": id, "x": (dad.center.x + 25) / c.comic.size.width, "y": dad.center.y / c.comic.size.height]]])
        let now = try ComicFile.read(url)
        let moved = try XCTUnwrap(now.comic.pages[0].figures(in: p.id).first)
        XCTAssertEqual(moved.center.x, dad.center.x + 25, accuracy: 0.5)
        XCTAssertEqual(moved.width, dad.width, accuracy: 0.01)
        XCTAssertEqual(try tip(now).x, from.x + 25, accuracy: 0.5)
        try await a.use("letter", ["page": 1, "add": [["panel": 2, "kind": "speech", "speaker": "DAD", "text": "Almost there."]]])
        let after = try ComicFile.read(url).comic.pages[0]
        XCTAssertEqual(after.figures(in: p.id).map(\.id), [dad.id])
        XCTAssertTrue(after.elements.contains { $0.words == "Almost there." })
    }

    func testPhotosStayWithTheirPeople() async throws {
        let a = Agent()
        let url = try await family(a)
        let face = try ComicFile.read(url).comic.cast[0].photos
        try await a.use("stage_cast")
        // Nobody loses their photos for being left out of a list, or for getting a new description.
        try await a.use(
            "change_comic",
            ["characters": [["name": "MIA", "role": "the daughter", "look": "a red coat"], ["name": "ROBOT", "look": "tall"]]])
        var now = try ComicFile.read(url).comic
        XCTAssertEqual(now.cast.map(\.name), ["MIA", "ROBOT", "DAD"])
        XCTAssertEqual(now.member("DAD")?.photos, face)
        XCTAssertEqual(ComicFile.mark(on: url)?.what, "Change Cast")
        // A new photo is on the pages at once.
        try await a.use("change_comic", ["characters": [["name": "MIA", "photos": [try photo(.hero, "mia.png")]]]])
        now = try ComicFile.read(url).comic
        let mia = try XCTUnwrap(now.member("MIA")?.photos.first)
        XCTAssertEqual(now.member("MIA")?.look, "a red coat")
        XCTAssertEqual(Set(now.pages[0].figures.filter { $0.who == "MIA" }.map(\.asset)), [mia])
        XCTAssertEqual(now.pages[0].figures.filter { $0.who == "DAD" }.map(\.asset), [face[0], face[0], face[0]])

        // They come along to the next comic.
        try await a.use("make_comic", ["title": "Lunch", "script": kitchen, "cast_from": "Breakfast", "open": false])
        let next = try ComicFile.read(folder.appendingPathComponent("Comics/Lunch.suddenly"))
        XCTAssertEqual(next.comic.cast, now.cast)
        XCTAssertNotNil(next.store.image(mia))
        for (path, why) in [
            ("/nowhere/dad.jpg", "no file"),
            (
                try {
                    let p = folder.appendingPathComponent("a.txt")
                    try Data("x".utf8).write(to: p)
                    return p.path
                }(), "isn't a picture"
            ),
        ] {
            await fails(why) {
                try await a.use("make_comic", ["title": "Never", "characters": [["name": "DAD", "photos": [path]]], "open": false])
            }
        }
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: folder.appendingPathComponent("Comics/Never.suddenly").path), "nothing is left behind")
    }

    func testAnAgentCanSeeWhoIsWho() async throws {
        let a = Agent()
        _ = try await family(a)
        let seen = try await a.content("look_at", ["cast": true])
        let words = seen.compactMap { $0["text"] as? String }
        let pictures = seen.compactMap { ($0["data"] as? String).flatMap { Data(base64Encoded: $0) } }
        XCTAssertEqual(
            words,
            [
                "DAD: the dad. Has a photo.", "MIA: the daughter. a yellow coat. Played by a drawn girl.",
                "BISCUIT: the dog. Played by a drawn dog.",
            ])
        XCTAssertEqual(pictures.count, 3)
        for p in pictures {
            XCTAssertNotNil(NSImage(data: p))
            XCTAssertLessThan(p.count, 300_000)
        }
        try await a.use("make_comic", ["title": "Empty", "open": false])
        await fails("Nobody is in the cast") { try await a.use("look_at", ["cast": true]) }
    }

    /// The cast is painted on its own first when there are photos, and every panel after that is made to match.
    func testPaintingAComicWithPhotos() async throws {
        let png = Exporter.png(TestArt.plain(width: 90, height: 60))!.base64EncodedString()
        FakeServer.calls = []
        FakeServer.route = { _ in (200, ["data": [["b64_json": png]], "usage": ["cost": 0.04]]) }
        setenv("OPENROUTER_API_KEY", "k", 1)
        Tools.session = FakeServer.session
        defer {
            FakeServer.route = nil
            Tools.session = .shared
            unsetenv("OPENROUTER_API_KEY")
        }
        let a = Agent()
        let url = try await family(a)
        let said = try await a.use("draw_panels", ["style": "storybook"])
        let now = try ComicFile.read(url)
        XCTAssertTrue(said.hasPrefix("Painted 4 panels, and the cast on its own before that."), said)
        XCTAssertEqual(ComicFile.mark(on: url)?.by, "An agent")
        XCTAssertEqual(FakeServer.calls.count, 5)
        XCTAssertTrue((FakeServer.calls[0].body["prompt"] as? String)?.contains("cast sheet") ?? false)
        XCTAssertTrue(
            FakeServer.calls.dropFirst().allSatisfy { ($0.body["input_references"] as? [Any])?.isEmpty == false },
            "everybody has something to go by")
        XCTAssertEqual(now.comic.sheet?.names, ["DAD", "MIA", "BISCUIT"])
        XCTAssertNotNil(now.comic.sheet.flatMap { now.store.image($0.asset) })
        XCTAssertTrue(now.comic.pages[0].root.panels.allSatisfy { $0.picture != nil })
        // Painted people replace the ones who stood there, and the sheet does for next time.
        FakeServer.calls = []
        try await a.use("stage_cast", ["page": 1, "panels": [2]])
        let again = try await a.use("draw_panels", ["redraw": true, "style": "storybook"])
        XCTAssertTrue(again.hasPrefix("Painted 4 panels."), again)
        XCTAssertEqual(FakeServer.calls.count, 4)
        XCTAssertTrue(try ComicFile.read(url).comic.pages[0].figures.isEmpty)
        let seen = try await a.content("look_at", ["cast": true])
        XCTAssertTrue(seen.contains { ($0["text"] as? String)?.contains("from left to right: DAD, MIA, BISCUIT") ?? false })
    }

    func testNothingIsPaintedOrPublishedWithoutAnAccount() async throws {
        let a = Agent()
        try await a.use("make_comic", ["title": "The Door", "script": story, "open": false])
        await fails("Settings") { try await a.use("draw_panels", ["page": 1]) }
        await fails("isn't connected to an account") { try await a.use("publish_comic") }
        await fails("isn't a picture") {
            try Data("hello".utf8).write(to: folder.appendingPathComponent("notes.txt"))
            try await a.use("add_pictures", ["pictures": [["file": folder.appendingPathComponent("notes.txt").path]]])
        }
    }

    // MARK: Drawings as SVG

    func testVectorArt() throws {
        func pixel(_ i: CGImage, _ x: Double, _ y: Double) -> [UInt8] {
            var p = [UInt8](repeating: 0, count: 4)
            let c = CGContext(
                data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(i, in: CGRect(x: -x * Double(i.width), y: -(1 - y) * Double(i.height), width: Double(i.width), height: Double(i.height)))
            return p
        }
        let i = try VectorArt.render(room("#2255aa"))
        XCTAssertEqual([i.width, i.height], [2000, 1500])
        // What fills a page of a book has to be finer than what fills a panel, but nobody needs more than a poster has.
        func side(_ w: Int, _ h: Int) throws -> Int {
            let i = try VectorArt.render("<svg viewBox=\"0 0 \(w) \(h)\"><rect width=\"\(w)\" height=\"\(h)\" fill=\"#234\"/></svg>")
            return max(i.width, i.height)
        }
        for size in PageSize.books {
            XCTAssertGreaterThanOrEqual(Double(try side(Int(size.width), Int(size.height))), (size.height + 18) / 72 * 300, size.name)
        }
        XCTAssertEqual(try side(3000, 2000), 4000)
        XCTAssertEqual(pixel(i, 0.1, 0.1).prefix(3).map { Int($0) / 16 }, [2, 5, 10])
        XCTAssertEqual(pixel(i, 0.75, 0.4), [255, 255, 255, 255])
        XCTAssertThrowsError(try VectorArt.render("a drawing of a cat")) { XCTAssertEqual($0 as? VectorArt.Failure, .unreadable) }
        XCTAssertThrowsError(try VectorArt.render("<svg viewBox=\"0 0 10 10\">\n<rect width=\"5\"></svg>")) {
            XCTAssertTrue($0.localizedDescription.contains("line 2"), $0.localizedDescription)
        }
        // However somebody writes the first tag.
        for tag in [
            "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 4 4'>",
            "<?xml version=\"1.0\"?>\n<svg\n  viewBox=\"0 0 4 4\"\n  xmlns = \"http://www.w3.org/2000/svg\">",
            "<svg xmlns:xlink='http://www.w3.org/1999/xlink' viewBox='0 0 4 4'>", "<svg width='4' height='4'>",
        ] {
            XCTAssertNoThrow(try VectorArt.render(tag + "<circle r='3'/></svg>"), tag)
        }
        XCTAssertThrowsError(try VectorArt.render("<svg viewBox=\"0 0 10 10\"></svg>")) { XCTAssertEqual($0 as? VectorArt.Failure, .empty) }
        // A drawing can't bring in other files.
        let secret = folder.appendingPathComponent("secret.png")
        try Exporter.png(i)!.write(to: secret)
        func drawing(_ href: String) -> String {
            "<svg xmlns:xlink=\"http://www.w3.org/1999/xlink\" viewBox=\"0 0 10 10\"><image \(href) width=\"10\" height=\"10\"/></svg>"
        }
        for address in ["href=\"\(secret.absoluteString)\"", "xlink:href='\(secret.path)'", "href = \"https://x.test/a.png\""] {
            XCTAssertThrowsError(try VectorArt.render(drawing(address)), address) { XCTAssertEqual($0 as? VectorArt.Failure, .outside) }
        }
        XCTAssertNoThrow(
            try VectorArt.render(drawing("href=\"data:image/png;base64,\(try Data(contentsOf: secret).base64EncodedString())\"")),
            "a picture inside the drawing is fine")
    }

    // MARK: Agents' own settings

    private func setup() -> AgentSetup {
        AgentSetup(home: folder, helper: URL(fileURLWithPath: "/Applications/My \"Best\" Apps/Suddenly.app/Contents/Helpers/suddenly"))
    }
    private func put(_ text: String, _ path: String) throws -> URL {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    /// A setup whose Claude says yes to the add-on, in the folder of the one that is running.
    private func setup(installingInto claude: String) -> AgentSetup {
        let into = folder.appendingPathComponent("Library/Application Support/\(claude)")
        return AgentSetup(home: folder, helper: setup().helper) { try AddOn.unpack($0, into: into) }
    }

    func testClaudeGetsAnAddOn() async throws {
        let s = setup(installingInto: "Claude")
        let support = folder.appendingPathComponent("Library/Application Support")
        XCTAssertFalse(s.isHere(.claude))
        // The old way: an entry in its settings, next to what else is there.
        let file = try put(
            "{\"globalShortcut\": \"Cmd+J\", \"mcpServers\": {\"files\": {\"command\": \"npx\", \"args\": [\"a/b\", 1.5, true]}, \"suddenly\": {\"command\": \"/Applications/My \\\"Best\\\" Apps/Suddenly.app/Contents/Helpers/suddenly\", \"args\": [\"mcp\"]}}}",
            "Library/Application Support/Claude/claude_desktop_config.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        XCTAssertTrue(s.isHere(.claude))
        XCTAssertTrue(s.isConnected(.claude), "somebody who connected it before still is")
        s.settle()
        XCTAssertTrue(s.isConnected(.claude), "it is all there is, so it stays")

        try await s.connect(.claude)
        let installed = support.appendingPathComponent("Claude/Claude Extensions/local.mcpb.suddenly.suddenly")
        let m =
            try JSONSerialization.jsonObject(with: Data(contentsOf: installed.appendingPathComponent("manifest.json"))) as! [String: Any]
        let run = (m["server"] as! [String: Any])["mcp_config"] as! [String: Any]
        for key in ["manifest_version", "name", "version", "description", "author", "server"] { XCTAssertNotNil(m[key], key) }
        XCTAssertEqual(run["args"] as? [String], ["${__dirname}/server/start.sh", s.helper.path])
        XCTAssertEqual((m["tools"] as? [[String: String]])?.count, Tools.all.count)
        XCTAssertNotNil(NSImage(contentsOf: installed.appendingPathComponent("icon.png")))
        // With both, every tool would be there twice.
        s.settle()
        XCTAssertTrue(s.isConnected(.claude))
        let left = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! NSDictionary
        XCTAssertEqual(
            left,
            [
                "globalShortcut": "Cmd+J",
                "mcpServers": ["files": ["command": "npx", "args": ["a/b", 1.5, true] as [Any]] as [String: Any]],
            ] as NSDictionary)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)

        // Another copy of the app, somewhere else, isn't this one. Nor does one count that is switched off.
        XCTAssertFalse(AgentSetup(home: folder, helper: URL(fileURLWithPath: "/tmp/suddenly")).isConnected(.claude))
        await fails("Extensions, and take Suddenly out") { try await s.disconnect(.claude) }
        _ = try put(
            "{\"isEnabled\": false}", "Library/Application Support/Claude/Claude Extensions Settings/local.mcpb.suddenly.suddenly.json")
        XCTAssertFalse(s.isConnected(.claude))
    }

    func testTwoClaudesOnOneMac() async throws {
        _ = try put("{}", "Library/Application Support/Claude/claude_desktop_config.json")
        _ = try put("{}", "Library/Application Support/Claude-Work/Claude Extensions/x/manifest.json")
        // Something else that is only called that.
        _ = try put("{}", "Library/Application Support/Claude-notes/a.json")
        try await setup(installingInto: "Claude-Work").connect(.claude)
        XCTAssertTrue(setup().reach == (1, 2))
        XCTAssertTrue(setup().isConnected(.claude))
        try await setup(installingInto: "Claude").connect(.claude)
        XCTAssertTrue(setup().reach == (2, 2))
    }

    func testTheAddOnFindsTheAppAgain() throws {
        // As if somebody had moved it from where it was to the Applications folder in their home.
        let helper = try put("#!/bin/sh\necho \"started $1\"\n", "Applications/Suddenly.app/Contents/Helpers/suddenly")
        let script = try put(AddOn.start, "start.sh")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        for old in ["/gone/Suddenly.app/Contents/Helpers/suddenly", helper.path]
        where old == helper.path || !FileManager.default.fileExists(atPath: "/Applications/Suddenly.app") {
            let p = Process()
            let out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [script.path, old]
            p.environment = ["HOME": folder.path]
            p.standardOutput = out
            try p.run()
            p.waitUntilExit()
            XCTAssertEqual(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "started mcp\n", old)
        }
    }

    // MARK: Without a connection

    func testToolsWorkAsCommands() async throws {
        let how = await AgentServer.once([])
        XCTAssertTrue(how.worked)
        for t in Tools.all where t.name != "start_here" { XCTAssertTrue(how.text.contains("  \(t.name): "), t.name) }
        XCTAssertTrue(how.text.contains("ASK WHAT ONLY THEY KNOW"))
        let help = await AgentServer.once(["help", "make_comic"])
        XCTAssertTrue(help.worked && help.text.contains("\"title\""))
        let made = await AgentServer.once(["make_comic", "-"]) {
            "{\"title\": \"Fog\", \"open\": false, \"script\": \"PAGE 1\\nPANEL 1: Mia in the kitchen.\\nMIA: Oh.\", \"characters\": [{\"name\": \"MIA\", \"role\": \"girl\"}]}"
        }
        XCTAssertTrue(made.worked, made.text)
        let path = ComicFile.folder.appendingPathComponent("Fog.suddenly").path
        let staged = await AgentServer.once(["stage_cast", "{\"comic\": \"\(path)\"}"])
        XCTAssertTrue(staged.worked, staged.text)
        let seen = await AgentServer.once(["look_at", "{\"comic\": \"\(path)\"}"])
        let picture = try XCTUnwrap(seen.text.split(separator: "\n").first { $0.hasPrefix("Picture: ") }.map { String($0.dropFirst(9)) })
        XCTAssertNotNil(NSImage(contentsOfFile: picture))
        try FileManager.default.removeItem(at: URL(fileURLWithPath: picture).deletingLastPathComponent())
        for (bad, says) in [
            (["fly"], "no tool called fly"), (["make_comic", "Fog"], "isn't a JSON object"), (["make_comic"], "“title” is missing"),
        ] {
            let r = await AgentServer.once(bad)
            XCTAssertFalse(r.worked)
            XCTAssertTrue(r.text.contains(says), r.text)
        }
    }

    func testAnAgentWithoutToolsIsToldWhatToDo() {
        for a in KnownAgent.allCases {
            let o = setup().opener(for: a)
            XCTAssertTrue(o.contains("Ask me what you need to know"))
            XCTAssertTrue(o.contains("Helpers/suddenly\" agent"))
            XCTAssertTrue(o.contains("Connect next to \(a.name)"))
        }
    }

    func testSettingsThatCannotBeReadAreLeftAlone() async throws {
        for text in ["{ // with a comment\n \"mcpServers\": {} }", "[]", "{\"mcpServers\": 7}"] {
            let file = try put(text, ".cursor/mcp.json")
            await fails("left alone") { try await self.setup().connect(.cursor) }
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), text)
        }
        await fails("Applications folder") {
            try await AgentSetup(
                home: folder,
                helper: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/y/Suddenly.app/Contents/Helpers/suddenly")
            ).connect(.cursor)
        }
    }

    func testCodexSettings() async throws {
        let s = setup()
        let mine =
            "[mcp_servers.suddenly]\ncommand = \"/Applications/My \\\"Best\\\" Apps/Suddenly.app/Contents/Helpers/suddenly\"\nargs = [\"mcp\"]\n"
        // Settings kept elsewhere, with a link to them. The link stays.
        let real = try put("# mine\nmodel = \"x\"\n\n[mcp_servers.other]\ncommand = \"a\" # why not\n", "dotfiles/codex.toml")
        let old = try String(contentsOf: real, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".codex"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent(".codex/config.toml"), withDestinationURL: real)
        for _ in 0..<2 { try await s.connect(.codex) }
        XCTAssertTrue(s.isConnected(.codex))
        XCTAssertEqual(try String(contentsOf: real, encoding: .utf8), old + "\n" + mine)
        XCTAssertEqual(
            try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(".codex/config.toml").path)[.type]
                as? FileAttributeType, .typeSymbolicLink)
        try await s.disconnect(.codex)
        XCTAssertEqual(
            try String(contentsOf: real, encoding: .utf8).trimmingCharacters(in: .newlines), old.trimmingCharacters(in: .newlines))
        // An older entry in the middle, with a part of its own: replaced, and what follows is kept.
        try Data(
            "a = 1\n[mcp_servers.\"suddenly\"]\ncommand = \"/old\"\n[mcp_servers.suddenly.env]\nX = \"1\"\n\n[tui]\ntheme = \"[mcp_servers.suddenly]\"\n"
                .utf8
        ).write(to: real)
        XCTAssertFalse(s.isConnected(.codex))
        try await s.connect(.codex)
        XCTAssertEqual(try String(contentsOf: real, encoding: .utf8), "a = 1\n[tui]\ntheme = \"[mcp_servers.suddenly]\"\n\n" + mine)
    }

    func testClaudeCodeIsAskedThroughItsOwnCommand() async throws {
        let s = setup()
        let command = try put(
            """
            #!/usr/bin/python3
            import json, os, sys
            home = os.environ["HOME"]; open(home + "/log", "a").write(json.dumps(sys.argv[1:]) + "\\n")
            path = home + "/.claude.json"; a = json.load(open(path)) if os.path.exists(path) else {"numStartups": 3}
            servers = a.setdefault("mcpServers", {})
            if sys.argv[2] == "remove":
                if "suddenly" not in servers: sys.exit("No MCP server found with name: suddenly")
                del servers["suddenly"]
            else: servers["suddenly"] = {"type": "stdio", "command": sys.argv[7], "args": sys.argv[8:]}
            json.dump(a, open(path, "w"))
            """, ".local/bin/claude")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: command.path)
        XCTAssertTrue(s.isHere(.claudeCode))
        XCTAssertFalse(s.isConnected(.claudeCode))
        try await s.connect(.claudeCode)
        XCTAssertTrue(s.isConnected(.claudeCode))
        let log = try String(contentsOf: folder.appendingPathComponent("log"), encoding: .utf8).split(separator: "\n").map {
            try! JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String]
        }
        XCTAssertEqual(
            log,
            [["mcp", "remove", "--scope", "user", "suddenly"], ["mcp", "add", "--scope", "user", "suddenly", "--", s.helper.path, "mcp"]])
        try await s.disconnect(.claudeCode)
        XCTAssertFalse(s.isConnected(.claudeCode))
        await fails("No MCP server found") { try await s.disconnect(.claudeCode) }
    }

    func testRequestsSurviveTheTripThroughAnAddress() throws {
        let ask = "Two people + a dragon & 100% “love”?\nPage 2: C#"
        for (a, start) in [(KnownAgent.claude, "claude://claude.ai/new?q="), (.claudeCode, "claude-cli://open?q=")] {
            let u = try XCTUnwrap(a.address(asking: ask))
            XCTAssertTrue(u.absoluteString.hasPrefix(start))
            XCTAssertFalse(u.absoluteString.contains("+"))
            XCTAssertEqual(URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, ask)
        }
        XCTAssertNil(KnownAgent.codex.address(asking: ask))
    }
}
