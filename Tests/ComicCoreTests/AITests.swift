import CoreGraphics
import XCTest

@testable import ComicCore

/// Stands in for the services so the requests can be checked and any answer tried.
final class FakeServer: URLProtocol {
    struct Call {
        var method = "", url: URL
        var headers: [String: String]
        var body: [String: Any]
        var raw = Data()
    }
    nonisolated(unsafe) static var calls: [Call] = []
    nonisolated(unsafe) static var answer: (Int, Int) -> (Int, [String: String], Any) = { _, _ in (200, [:], [:]) }
    /// Answers by what is asked for, where that matters.
    nonisolated(unsafe) static var route: ((Call) -> (Int, Any))?
    /// Several calls can come at once.
    private static let lock = NSLock()

    static var session: URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [FakeServer.self]
        return URLSession(configuration: c)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let s = request.httpBodyStream {
            s.open()
            var b = [UInt8](repeating: 0, count: 65536)
            while case let n = s.read(&b, maxLength: b.count), n > 0 { data.append(b, count: n) }
            s.close()
        }
        let call = Call(
            method: request.httpMethod ?? "", url: request.url!, headers: request.allHTTPHeaderFields ?? [:],
            body: (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:], raw: data)
        let (code, headers, body) = Self.lock.withLock { () -> (Int, [String: String], Any) in
            Self.calls.append(call)
            if let (code, body) = Self.route?(call) { return (code, [:], body) }
            return Self.answer(Self.calls.count, 0)
        }
        client?.urlProtocol(
            self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: (body as? String).map { Data($0.utf8) } ?? (try! JSONSerialization.data(withJSONObject: body)))
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class AITests: XCTestCase {
    override func setUp() {
        FakeServer.calls = []
        FakeServer.route = nil
    }
    private var router: OpenRouter { OpenRouter(key: "k", session: FakeServer.session, patience: 0) }
    private var jev: Director { Director(key: "k", session: FakeServer.session, patience: 0) }
    private func chat(_ content: String) -> Any { ["choices": [["message": ["role": "assistant", "content": content]]]] }

    func testWritingAScript() async throws {
        let reply =
            #"{"title":"Fish","characters":[{"name":"Olga","look":"a gray cat"}],"pages":[{"panels":[{"description":"A pier.\nDawn.","lines":[{"kind":"caption","speaker":"","text":"Dawn.","off_panel":false},{"kind":"shout","speaker":"Olga","text":"FISH!","off_panel":false},{"kind":"effect","speaker":"","text":"SPLOSH","off_panel":false},{"kind":"speech","speaker":"Olga","text":"  ","off_panel":false}]}]}]}"#
        FakeServer.answer = { _, _ in (200, [:], self.chat("```json\n\(reply)\n```")) }
        let (script, cast) = try await Writer(router).write(.init(idea: "a cat wants fish", pages: 1, panels: 3))
        XCTAssertEqual(script.title, "Fish")
        XCTAssertEqual(cast, [CastMember(name: "OLGA", look: "a gray cat")])
        XCTAssertEqual(
            script.pages[0].panels[0].lines.map(\.kind), [.balloon(.caption), .balloon(.shout), .effect], "blank lines are dropped")
        XCTAssertEqual(
            Script(parsing: script.text).pages[0].panels[0].lines, script.pages[0].panels[0].lines, "it survives being shown as text")

        let call = try XCTUnwrap(FakeServer.calls.first)
        XCTAssertEqual(call.url.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(call.headers["Authorization"], "Bearer k")
        let format = try XCTUnwrap((call.body["response_format"] as? [String: Any])?["json_schema"] as? [String: Any])
        XCTAssertEqual(format["strict"] as? Bool, true)
    }

    func testDrawingAPanel() async throws {
        let png = Exporter.png(TestArt.plain(width: 32, height: 20))!
        FakeServer.answer = { _, _ in (200, [:], ["data": [["b64_json": png.base64EncodedString()]], "usage": ["cost": 0.04]]) }
        let cast = [CastMember(name: "OLGA", look: "a gray cat"), CastMember(name: "REX", look: "a red robot")]
        let d = try await Illustrator(router).draw(
            "Olga on a pier", style: .clear, cast: cast, aspect: 1.7, references: [.init(png, .panel)])
        XCTAssertEqual(d.data, png)
        XCTAssertEqual(d.cost, 0.04)
        let call = try XCTUnwrap(FakeServer.calls.first)
        let prompt = call.body["prompt"] as! String
        XCTAssertEqual(call.url.absoluteString, "https://openrouter.ai/api/v1/images")
        XCTAssertEqual(call.body["aspect_ratio"] as? String, "16:9")
        XCTAssertTrue(prompt.contains("a gray cat"))
        XCTAssertFalse(prompt.contains("red robot"), "only characters in the scene")
        XCTAssertTrue(
            ((call.body["input_references"] as? [[String: Any]])?.first?["image_url"] as? [String: String])?["url"]?.hasPrefix(
                "data:image/jpeg;base64,") ?? false)
    }

    /// Photos go along with whoever is in the panel, and with nobody else.
    func testTheStorySaysWhoIsInIt() async throws {
        let facts = Writer.Brief(
            idea: "a lost shoe", cast: [CastMember(name: "DAD", look: "a beard", role: "the dad", photos: ["x"]), CastMember(name: "MIA")],
            guidance: "Keep it short.", staged: true
        ).facts
        for part in ["Keep it short.", "- DAD: the dad; a beard (a real person", "\n- MIA\n", "kitchen", "rooftops"] {
            XCTAssertTrue(facts.contains(part), "\(part) is missing from:\n\(facts)")
        }
        XCTAssertEqual(Writer.Brief(idea: "x", storybook: true).facts, Writer.Brief.toldBelow)
        XCTAssertEqual(Writer.Brief(idea: "x").facts, "")
        // A writer who makes up what somebody with a photo looks like isn’t believed, and nobody gets lost.
        let given = [
            CastMember(name: "DAD", role: "the dad", photos: ["x"]), CastMember(name: "MIA", role: "the daughter"),
            CastMember(name: "ZOE", look: "red hair"),
        ]
        let cast = Writer.cast(
            given,
            met: [
                CastMember(name: "MIA", look: "six, a yellow coat"), CastMember(name: "DAD", look: "bald"),
                CastMember(name: "THE MAILMAN", look: "tall"),
            ])
        XCTAssertEqual(
            cast,
            [
                given[0], CastMember(name: "MIA", look: "six, a yellow coat", role: "the daughter"), given[2],
                CastMember(name: "THE MAILMAN", look: "tall"),
            ])
    }

    func testTheCastIsDrawnFirstAndThenGoneBy() async throws {
        let png = Exporter.png(TestArt.plain(width: 60, height: 40))!
        let store = AssetStore()
        FakeServer.answer = { _, _ in (200, [:], ["data": [["b64_json": png.base64EncodedString()]], "usage": ["cost": 0.04]]) }
        let photo = store.add(TestArt.cutOut(.man, height: 200))!
        var c = Comic(
            script: "PAGE 1\n" + (1...4).map { "PANEL \($0): Dad and Mia." }.joined(separator: "\n"),
            cast: [CastMember(name: "MIA", look: "a yellow coat"), CastMember(name: "DAD", photos: [photo]), CastMember(name: "SAM")])
        c = c.laidOut(staged: false, store: store)
        let jobs = c.jobs()
        XCTAssertEqual(jobs.count, 4)
        // It takes photos, and more than a panel or two, for it to be worth a picture of its own.
        XCTAssertTrue(c.wantsSheet(in: .clear, for: 4))
        XCTAssertFalse(c.wantsSheet(in: .clear, for: 2))
        XCTAssertFalse(Comic(cast: [CastMember(name: "MIA", look: "a coat")]).wantsSheet(in: .clear, for: 9))

        var studio = Studio(router, style: .clear, going: c, store)
        XCTAssertEqual(studio.references(for: jobs[0], of: c, store).map(\.kind), [.photo("DAD")])
        let sheet = try await studio.drawSheet(c, store)
        c.sheet = sheet
        XCTAssertEqual(sheet.names, ["DAD", "MIA"], "photos first, and nobody we know nothing about")
        XCTAssertEqual(sheet.style, .clear)
        XCTAssertEqual(studio.cost, 0.04)
        let asked = try XCTUnwrap(FakeServer.calls.first?.body)
        XCTAssertEqual((asked["input_references"] as? [Any])?.count, 1)
        XCTAssertTrue((asked["prompt"] as! String).contains("1. DAD"))
        XCTAssertFalse(c.wantsSheet(in: .clear, for: 4))
        XCTAssertTrue(c.wantsSheet(in: .noir, for: 4), "in another style they look different")

        // From now on they are drawn after the sheet, and later panels after earlier ones, too.
        XCTAssertEqual(studio.references(for: jobs[0], of: c, store).map(\.kind), [.sheet(["DAD", "MIA"])])
        for j in jobs.prefix(3) {
            let id = try await studio.draw(j, of: c, store)
            XCTAssertNotNil(id)
        }
        XCTAssertEqual(studio.references(for: jobs[3], of: c, store).map(\.kind), [.sheet(["DAD", "MIA"]), .panel, .panel, .panel])
        XCTAssertEqual(studio.cost, 0.16, accuracy: 0.0001)
        XCTAssertTrue(try FileTests.saved(c).contains(sheet.asset), "it is kept with the comic")
    }

    func testRetriesThenGivesUpPolitely() async throws {
        FakeServer.answer = { n, _ in
            n < 3 ? (429, ["Retry-After": "0"], ["error": ["message": "slow down"]]) : (200, [:], ["data": [["b64_json": "AA=="]]])
        }
        _ = try await router.draw("x", aspect: 1)
        XCTAssertEqual(FakeServer.calls.count, 3)
        let failures: [(Int, Any, AIFailure)] = [
            (401, ["error": ["message": "no"]], .badKey("OpenRouter")),
            (402, ["error": ["message": "no", "metadata": ["limit_source": "openrouter_credits"]]], .noCredit("OpenRouter")),
            (403, ["error": ["message": "no", "metadata": ["limit_source": "openrouter_key_limit"]]], .noCredit("OpenRouter")),
            (529, [:], .busy("OpenRouter")),
            (400, ["error": ["message": "bad size"]], .server("OpenRouter", 400, "bad size")),
            (200, ["surprise": 1], .garbled("OpenRouter")),
        ]
        for (code, body, expected) in failures {
            FakeServer.answer = { _, _ in (code, ["Retry-After": "0"], body) }
            do {
                _ = try await router.draw("x", aspect: 1)
                XCTFail("\(code) should fail")
            } catch { XCTAssertEqual(error as? AIFailure, expected) }
        }
    }

    func testNoKeyNoRequest() async {
        do {
            _ = try await OpenRouter(key: "", session: FakeServer.session).draw("x", aspect: 1)
            XCTFail()
        } catch { XCTAssertEqual(error as? AIFailure, .noKey("OpenRouter")) }
        XCTAssertTrue(FakeServer.calls.isEmpty)
    }

    func testAModelOnThisMacNeedsNoKey() async throws {
        FakeServer.answer = { _, _ in (200, [:], ["data": [["b64_json": "AA=="]]]) }
        _ = try await OpenRouter(key: "", base: URL(string: "http://localhost:11434/v1")!, session: FakeServer.session).draw("x", aspect: 1)
        XCTAssertEqual(FakeServer.calls.first?.url.absoluteString, "http://localhost:11434/v1/images")
        XCTAssertNil(FakeServer.calls.first?.headers["Authorization"])
    }

    func testDeliveriesOnlyChangeWhatIsUnsaid() async throws {
        let script = Script(parsing: "PANEL 1: A cave.\nMIA: Hello?\nREX (whispering): Shh.\nMIA: Who said that\nCAPTION: Later.")
        FakeServer.answer = { _, _ in
            (
                200, [:],
                [
                    "answers": [
                        "p0l0": ["type": "choice", "choice": "shout", "confidence": 0.9, "probabilities": ["shout": 0.9]],
                        "p0l2": ["type": "choice", "choice": "thought", "confidence": 0.3, "probabilities": ["thought": 0.3]],
                    ]
                ]
            )
        }
        let out = try await jev.deliveries(for: script)
        XCTAssertEqual(
            out.pages[0].panels[0].lines.map(\.kind), [.balloon(.shout), .balloon(.whisper), .balloon(.speech), .balloon(.caption)],
            "unsure answers are ignored")
        let questions = try XCTUnwrap(FakeServer.calls.first?.body["questions"] as? [String: Any])
        XCTAssertEqual(questions.keys.sorted(), ["p0l0", "p0l2"])
        XCTAssertEqual(FakeServer.calls.first?.url.absoluteString, "https://api.typesafe.ai/v1/systemone")
        XCTAssertNil(FakeServer.calls.first?.headers["TypeSafe-Danger-Zone-Images"])
    }

    func testFindingWhoIsWho() async throws {
        FakeServer.answer = { _, _ in
            (
                200, [:],
                [
                    "answers": [
                        "seen0": ["type": "noul", "noul": 0.9],
                        "face0": ["type": "box", "box": ["top": 0.2, "bottom": 0.5, "left": 0.6, "right": 0.8], "confidence": 0.8],
                        "seen1": ["type": "noul", "noul": 0.1],
                        "face1": ["type": "box", "box": ["top": 0.2, "bottom": 0.5, "left": 0.1, "right": 0.2], "confidence": 0.8],
                    ]
                ]
            )
        }
        let faces = try await jev.faces(of: [CastMember(name: "MIA"), CastMember(name: "REX")], in: Data([1, 2, 3]))
        XCTAssertEqual(faces.map(\.name), ["MIA"], "people who aren't there are left out")
        XCTAssertEqual(faces[0].box.minX, 0.6, accuracy: 0.001)
        XCTAssertEqual(FakeServer.calls[0].headers["TypeSafe-Danger-Zone-Images"], "true")

        // The name decides whose balloon points where, whatever the order.
        var comic = Comic(size: PageSize(name: "T", width: 420, height: 320))
        let store = AssetStore()
        let id = store.add(TestArt.plain(width: 800, height: 600))!
        store.setScene(
            SceneInfo(faces: [
                .init(box: CGRect(x: 0.1, y: 0.5, width: 0.2, height: 0.3), mouth: CGPoint(x: 0.2, y: 0.7), name: "REX"),
                .init(box: CGRect(x: 0.7, y: 0.5, width: 0.2, height: 0.3), mouth: CGPoint(x: 0.8, y: 0.7), name: "MIA"),
            ]), for: id)
        comic.pages = [Page(root: .panel(Panel(picture: Picture(asset: id))))]
        let out = AutoLetterer(comic, store: store).letter(
            comic.layout(comic.pages[0]).panels[0], [.init(.balloon(.speech), speaker: "MIA", text: "Hi.")])
        guard case .balloon(let b) = out[0] else { return XCTFail() }
        XCTAssertGreaterThan(b.tails[0].tip.x, 210)
    }

    func testMatchingPicturesToPanels() {
        XCTAssertEqual(Director.assign([[0.1, 0.9], [0.4, 0.6]], panels: 2), [1, 0])
        XCTAssertEqual(Director.assign([[0, 0, 0], [1, 0, 0]], panels: 3), [1, 0, nil])
        XCTAssertEqual(Director.assign([[1], [1]], panels: 1).compactMap { $0 }.count, 1)
    }
}
