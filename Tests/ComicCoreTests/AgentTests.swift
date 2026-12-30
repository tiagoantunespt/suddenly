import CoreGraphics
import PDFKit
import XCTest
@testable import ComicCore

/// An agent at the other end of the line.
private final class Agent: @unchecked Sendable {
    private let lock = NSLock()
    private var said: [[String: Any]] = [], n = 0
    private(set) var server: AgentServer!
    init() { server = AgentServer { [unowned self] d in let m = try! JSONSerialization.jsonObject(with: d) as! [String: Any]; lock.withLock { said.append(m) } } }

    var all: [[String: Any]] { lock.withLock { said } }
    func send(_ m: [String: Any]) { server.receive(String(decoding: try! JSONSerialization.data(withJSONObject: m.merging(["jsonrpc": "2.0"]) { a, _ in a }), as: UTF8.self)) }

    func ask(_ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
        n += 1; let id = n
        send(["id": id, "method": method, "params": params])
        for _ in 0..<6000 {
            if let m = all.first(where: { $0["id"] as? Int == id }) { XCTAssertEqual(m["jsonrpc"] as? String, "2.0"); return m }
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
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("suddenly-tests-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        setenv("SUDDENLY_COMICS", folder.appendingPathComponent("Comics").path, 1); setenv("SUDDENLY_ACCOUNT", folder.appendingPathComponent("account.json").path, 1); setenv("SUDDENLY_FAKE_AI", "", 1)
        unsetenv("OPENROUTER_API_KEY")
    }
    override func tearDown() { for v in ["SUDDENLY_COMICS", "SUDDENLY_ACCOUNT", "SUDDENLY_FAKE_AI"] { unsetenv(v) }; try? FileManager.default.removeItem(at: folder) }

    private func fails(_ part: String, _ body: () async throws -> Void, line: UInt = #line) async {
        do { try await body(); XCTFail("should have been refused", line: line) } catch { XCTAssertTrue(error.localizedDescription.contains(part), error.localizedDescription, line: line) }
    }

    // MARK: Talking

    func testOldAndNewClientsAreUnderstood() async throws {
        let a = Agent()
        for v in AgentServer.older {
            let r = try await a.ask("initialize", ["protocolVersion": v, "capabilities": [:] as [String: Any], "clientInfo": ["name": "claude-ai", "version": "1"]])["result"] as? [String: Any]
            XCTAssertEqual(r?["protocolVersion"] as? String, v)
            XCTAssertLessThan((r?["instructions"] as? String ?? "").count, 2000, "some clients cut it off there")
        }
        // A version from the future gets the newest that still works this way.
        let future = try await a.ask("initialize", ["protocolVersion": "2031-01-01"])["result"] as? [String: Any]
        XCTAssertEqual(future?["protocolVersion"] as? String, "2025-11-25")
        XCTAssertEqual(a.server.bench.who, "Claude")

        // Since July 2026 every request says which version it speaks, and nothing comes before it.
        let b = Agent(), meta: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientInfo": ["name": "codex-cli"]]
        let list = try await b.ask("tools/list", ["_meta": meta])["result"] as? [String: Any]
        XCTAssertEqual(list?["resultType"] as? String, "complete"); XCTAssertNotNil(list?["ttlMs"]); XCTAssertEqual(list?["cacheScope"] as? String, "public")
        XCTAssertEqual(b.server.bench.who, "Codex")
        let found = try await b.ask("server/discover", ["_meta": meta])["result"] as? [String: Any]
        XCTAssertEqual(found?["supportedVersions"] as? [String], ["2026-07-28"])
        let refused = try await b.ask("tools/list", ["_meta": ["io.modelcontextprotocol/protocolVersion": "2031-01-01"]])["error"] as? [String: Any]
        XCTAssertEqual(refused?["code"] as? Int, -32022)
    }

    func testToolsDescribeThemselves() async throws {
        let r = try await Agent().ask("tools/list")["result"] as? [String: Any], tools = try XCTUnwrap(r?["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 14)
        XCTAssertNil(r?["resultType"], "older clients don't know about it")
        for t in tools {
            let name = t["name"] as! String, schema = t["inputSchema"] as! [String: Any], fields = schema["properties"] as! [String: Any]
            XCTAssertNotNil(name.wholeMatch(of: #/[a-z_]{1,64}/#)); XCTAssertEqual(schema["type"] as? String, "object")
            XCTAssertTrue((schema["required"] as? [String] ?? []).allSatisfy { fields[$0] != nil }, name)
            XCTAssertNotNil((t["annotations"] as? [String: Any])?["readOnlyHint"])
        }
        let looks = Set(tools.filter { ($0["annotations"] as! [String: Any])["readOnlyHint"] as? Bool == true }.map { $0["name"] as! String })
        XCTAssertEqual(looks, ["list_comics", "read_comic", "look_at"])
    }

    func testMistakesAreAnswered() async throws {
        let a = Agent()
        a.server.receive("  "); XCTAssertTrue(a.all.isEmpty)
        a.server.receive("{nonsense")
        XCTAssertEqual((a.all.first?["error"] as? [String: Any])?["code"] as? Int, -32700)
        let unknown = try await a.ask("resources/list"); XCTAssertEqual((unknown["error"] as? [String: Any])?["code"] as? Int, -32601)
        let tool = try await a.ask("tools/call", ["name": "format_disk"]); XCTAssertEqual((tool["error"] as? [String: Any])?["code"] as? Int, -32602)
        // Words a model can act on.
        await fails("“title” is missing") { try await a.use("make_comic") }
        await fails("“title” should be text") { try await a.use("make_comic", ["title": 7]) }
        await fails("Which comic?") { try await a.use("read_comic") }
        await fails("There is no comic called “nope”") { try await a.use("read_comic", ["comic": "nope"]) }
        await fails("There is no comic at /nowhere.suddenly") { try await a.use("read_comic", ["comic": "/nowhere.suddenly"]) }
        let ping = try await a.ask("ping"); XCTAssertNotNil(ping["result"])
        // Nobody waits for an answer to these.
        let before = a.all.count
        a.send(["method": "notifications/initialized"]); XCTAssertEqual(a.all.count, before)
    }

    func testATakenBackRequestGetsNoAnswer() async throws {
        let a = Agent()
        try await a.use("make_comic", ["title": "Long", "script": (1...6).map { "PAGE \($0)\nPANEL 1: Sea.\nCAPTION: \($0)" }.joined(separator: "\n"), "open": false])
        a.send(["id": "x", "method": "tools/call", "params": ["name": "look_at", "arguments": ["pages": [1, 2, 3, 4]]]])
        a.send(["method": "notifications/cancelled", "params": ["requestId": "x"]])
        for _ in 0..<3 { _ = try await a.use("look_at", ["pages": [1]]) }
        XCTAssertFalse(a.all.contains { $0["id"] as? String == "x" })
    }

    // MARK: Making a comic

    private let story = "TITLE: The Door\nPAGE 1\nPANEL 1: A robot at a door.\nROBOT: Knock knock.\nPANEL 2: Nobody answers.\nROBOT (thinking): Rude.\nPANEL 3: The door falls over.\nSFX: BAM!"
    private func room(_ color: String) -> String { "<svg viewBox=\"0 0 400 300\"><rect width=\"400\" height=\"300\" fill=\"\(color)\"/><circle cx=\"300\" cy=\"120\" r=\"60\" fill=\"#fff\" stroke=\"#111\" stroke-width=\"6\"/></svg>" }

    func testAComicFromAScriptToAFile() async throws {
        let a = Agent(), made = try await a.use("make_comic", ["title": "The Door", "script": story, "open": false])
        XCTAssertTrue(made.contains("Panel 3") && made.contains("BAM!"), made)
        let url = folder.appendingPathComponent("Comics/The Door.suddenly")
        XCTAssertEqual(try ComicFile.read(url).comic.pages[0].elements.count, 3)

        // Art in one panel, with somebody's face in it: the balloon points there.
        try await a.use("add_pictures", ["pictures": [["page": 1, "panel": 1, "svg": room("#2255aa"), "people": [["name": "Robot", "x": 0.75, "y": 0.4, "size": 0.4]]]]])
        let now = try ComicFile.read(url), first = now.comic.layout(now.comic.pages[0]).panels[0]
        XCTAssertNotNil(first.panel.picture)
        guard case .balloon(let b) = try XCTUnwrap(now.comic.pages[0].elements.first(where: { $0.words == "Knock knock." })), let tip = b.tails.first?.tip else { return XCTFail() }
        XCTAssertGreaterThan(tip.x, first.bounds.midX, "the speaker is on the right"); XCTAssertTrue(first.bounds.contains(tip))
        XCTAssertEqual(ComicFile.mark(on: url)?.what, "Add Picture")

        // The rest go into the empty panels, sent the way some agents do: as text with JSON in it.
        let rest = String(decoding: try JSONSerialization.data(withJSONObject: [["svg": room("#aa5522")], ["svg": room("#22aa55")]]), as: UTF8.self)
        try await a.use("add_pictures", ["pictures": rest])
        XCTAssertTrue(try ComicFile.read(url).comic.pages[0].root.panels.allSatisfy { $0.picture != nil })

        let seen = try await a.content("look_at", ["pages": [1]]), jpeg = try XCTUnwrap(seen.compactMap { $0["data"] as? String }.first.flatMap { Data(base64Encoded: $0) })
        XCTAssertNotNil(NSImage(data: jpeg)); XCTAssertLessThan(jpeg.count, 1_000_000, "agents have limits")

        try await a.use("letter", ["page": 1, "add": [["panel": 2, "kind": "caption", "text": "Three days later."]]])
        let words = try ComicFile.read(url).comic.pages[0].elements.compactMap(\.words)
        XCTAssertEqual(Set(words), ["Knock knock.", "Rude.", "BAM!", "Three days later."])

        // Exports never replace anything.
        for name in ["The Door.pdf", "The Door 2.pdf"] {
            let said = try await a.use("export_comic", ["format": "pdf"]); XCTAssertTrue(said.contains(name), said)
        }
        XCTAssertEqual(PDFDocument(url: folder.appendingPathComponent("Comics/The Door 2.pdf"))?.pageCount, 1)
    }

    func testChangingPages() async throws {
        let a = Agent(), url = folder.appendingPathComponent("Comics/The Door.suddenly")
        try await a.use("make_comic", ["title": "The Door", "script": story, "open": false])
        try await a.use("add_pictures", ["pictures": [["svg": room("#225")], ["svg": room("#522")], ["svg": room("#252")]]])
        let pictures = try ComicFile.read(url).comic.pages[0].root.panels.compactMap(\.picture?.asset)
        try await a.use("change_pages", ["action": "layout", "page": 1, "rows": [[1], [2, 1]], "slant": 0.06])
        let now = try ComicFile.read(url).comic
        XCTAssertEqual(now.layout(now.pages[0]).panels.compactMap(\.panel.picture?.asset), pictures, "in the same order")
        for (e, p) in zip(now.pages[0].elements, now.layout(now.pages[0]).panels) { XCTAssertTrue(p.bounds.contains(e.center), "“\(e.words ?? "")” went along with its panel") }
        await fails("has 3 pictures") { try await a.use("change_pages", ["action": "layout", "rows": [[1, 1]]]) }
        await fails("It is the only page") { try await a.use("change_pages", ["action": "remove", "page": 1]) }
        try await a.use("change_pages", ["action": "add", "rows": [[1, 1]]])
        try await a.use("change_pages", ["action": "move", "page": 2, "to": 1])
        XCTAssertEqual(try ComicFile.read(url).comic.pages.map(\.root.panels.count), [2, 3])
        await fails("There is no page 9") { try await a.use("change_pages", ["action": "remove", "page": 9]) }
        // Refused changes changed nothing.
        XCTAssertEqual(try ComicFile.read(url).comic.pages.count, 2)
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
            let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(i, in: CGRect(x: -x * Double(i.width), y: -(1 - y) * Double(i.height), width: Double(i.width), height: Double(i.height)))
            return p
        }
        let i = try VectorArt.render(room("#2255aa"))
        XCTAssertEqual([i.width, i.height], [2000, 1500])
        XCTAssertEqual(pixel(i, 0.1, 0.1).prefix(3).map { Int($0) / 16 }, [2, 5, 10]); XCTAssertEqual(pixel(i, 0.75, 0.4), [255, 255, 255, 255])
        XCTAssertThrowsError(try VectorArt.render("a drawing of a cat")) { XCTAssertEqual($0 as? VectorArt.Failure, .unreadable) }
        XCTAssertThrowsError(try VectorArt.render("<svg viewBox=\"0 0 10 10\">\n<rect width=\"5\"></svg>")) { XCTAssertTrue($0.localizedDescription.contains("line 2"), $0.localizedDescription) }
        // However somebody writes the first tag.
        for tag in ["<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 4 4'>", "<?xml version=\"1.0\"?>\n<svg\n  viewBox=\"0 0 4 4\"\n  xmlns = \"http://www.w3.org/2000/svg\">", "<svg xmlns:xlink='http://www.w3.org/1999/xlink' viewBox='0 0 4 4'>", "<svg width='4' height='4'>"] {
            XCTAssertNoThrow(try VectorArt.render(tag + "<circle r='3'/></svg>"), tag)
        }
        XCTAssertThrowsError(try VectorArt.render("<svg viewBox=\"0 0 10 10\"></svg>")) { XCTAssertEqual($0 as? VectorArt.Failure, .empty) }
        // A drawing can't bring in other files.
        let secret = folder.appendingPathComponent("secret.png")
        try Exporter.png(i)!.write(to: secret)
        func drawing(_ href: String) -> String { "<svg xmlns:xlink=\"http://www.w3.org/1999/xlink\" viewBox=\"0 0 10 10\"><image \(href) width=\"10\" height=\"10\"/></svg>" }
        for address in ["href=\"\(secret.absoluteString)\"", "xlink:href='\(secret.path)'", "href = \"https://x.test/a.png\""] { XCTAssertThrowsError(try VectorArt.render(drawing(address)), address) { XCTAssertEqual($0 as? VectorArt.Failure, .outside) } }
        XCTAssertNoThrow(try VectorArt.render(drawing("href=\"data:image/png;base64,\(try Data(contentsOf: secret).base64EncodedString())\"")), "a picture inside the drawing is fine")
    }

    // MARK: Agents' own settings

    private func setup() -> AgentSetup { AgentSetup(home: folder, helper: URL(fileURLWithPath: "/Applications/My \"Best\" Apps/Suddenly.app/Contents/Helpers/suddenly")) }
    private func put(_ text: String, _ path: String) throws -> URL {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url); return url
    }

    func testClaudesSettingsKeepWhatIsInThem() async throws {
        let s = setup()
        XCTAssertFalse(s.isHere(.claude))
        let file = try put("{\"globalShortcut\": \"Cmd+J\", \"mcpServers\": {\"files\": {\"command\": \"npx\", \"args\": [\"a/b\", 1.5, true]}}}", "Library/Application Support/Claude/claude_desktop_config.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        func read() throws -> NSDictionary { try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! NSDictionary }
        let old = try read()
        XCTAssertTrue(s.isHere(.claude)); XCTAssertFalse(s.isConnected(.claude))
        for _ in 0..<2 { try await s.connect(.claude) }
        XCTAssertTrue(s.isConnected(.claude))
        let mine = (try read()["mcpServers"] as! [String: Any])["suddenly"] as! [String: Any]
        XCTAssertEqual(mine["command"] as? String, s.helper.path); XCTAssertEqual(mine["args"] as? [String], ["mcp"])
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        try await s.disconnect(.claude)
        XCTAssertEqual(try read(), old)
        // Another copy of the app, somewhere else, isn't this one.
        try await s.connect(.claude)
        XCTAssertFalse(AgentSetup(home: folder, helper: URL(fileURLWithPath: "/tmp/suddenly")).isConnected(.claude))
    }

    func testSettingsThatCannotBeReadAreLeftAlone() async throws {
        for text in ["{ // with a comment\n \"mcpServers\": {} }", "[]", "{\"mcpServers\": 7}"] {
            let file = try put(text, ".cursor/mcp.json")
            await fails("left alone") { try await self.setup().connect(.cursor) }
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), text)
        }
        await fails("Applications folder") { try await AgentSetup(home: folder, helper: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/y/Suddenly.app/Contents/Helpers/suddenly")).connect(.cursor) }
    }

    func testCodexSettings() async throws {
        let s = setup(), mine = "[mcp_servers.suddenly]\ncommand = \"/Applications/My \\\"Best\\\" Apps/Suddenly.app/Contents/Helpers/suddenly\"\nargs = [\"mcp\"]\n"
        // Settings kept elsewhere, with a link to them. The link stays.
        let real = try put("# mine\nmodel = \"x\"\n\n[mcp_servers.other]\ncommand = \"a\" # why not\n", "dotfiles/codex.toml"), old = try String(contentsOf: real, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".codex"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent(".codex/config.toml"), withDestinationURL: real)
        for _ in 0..<2 { try await s.connect(.codex) }
        XCTAssertTrue(s.isConnected(.codex))
        XCTAssertEqual(try String(contentsOf: real, encoding: .utf8), old + "\n" + mine)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(".codex/config.toml").path)[.type] as? FileAttributeType, .typeSymbolicLink)
        try await s.disconnect(.codex)
        XCTAssertEqual(try String(contentsOf: real, encoding: .utf8).trimmingCharacters(in: .newlines), old.trimmingCharacters(in: .newlines))
        // An older entry in the middle, with a part of its own: replaced, and what follows is kept.
        try Data("a = 1\n[mcp_servers.\"suddenly\"]\ncommand = \"/old\"\n[mcp_servers.suddenly.env]\nX = \"1\"\n\n[tui]\ntheme = \"[mcp_servers.suddenly]\"\n".utf8).write(to: real)
        XCTAssertFalse(s.isConnected(.codex))
        try await s.connect(.codex)
        XCTAssertEqual(try String(contentsOf: real, encoding: .utf8), "a = 1\n[tui]\ntheme = \"[mcp_servers.suddenly]\"\n\n" + mine)
    }

    func testClaudeCodeIsAskedThroughItsOwnCommand() async throws {
        let s = setup(), command = try put("""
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
        XCTAssertTrue(s.isHere(.claudeCode)); XCTAssertFalse(s.isConnected(.claudeCode))
        try await s.connect(.claudeCode)
        XCTAssertTrue(s.isConnected(.claudeCode))
        let log = try String(contentsOf: folder.appendingPathComponent("log"), encoding: .utf8).split(separator: "\n").map { try! JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String] }
        XCTAssertEqual(log, [["mcp", "remove", "--scope", "user", "suddenly"], ["mcp", "add", "--scope", "user", "suddenly", "--", s.helper.path, "mcp"]])
        try await s.disconnect(.claudeCode)
        XCTAssertFalse(s.isConnected(.claudeCode))
        await fails("No MCP server found") { try await s.disconnect(.claudeCode) }
    }

    func testRequestsSurviveTheTripThroughAnAddress() throws {
        let ask = "Two people + a dragon & 100% “love”?\nPage 2: C#"
        for (a, start) in [(KnownAgent.claude, "claude://claude.ai/new?q="), (.claudeCode, "claude-cli://open?q=")] {
            let u = try XCTUnwrap(a.address(asking: ask))
            XCTAssertTrue(u.absoluteString.hasPrefix(start)); XCTAssertFalse(u.absoluteString.contains("+"))
            XCTAssertEqual(URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, ask)
        }
        XCTAssertNil(KnownAgent.codex.address(asking: ask))
    }
}
