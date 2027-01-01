import CoreGraphics
import XCTest

@testable import ComicCore

/// Pictures for a book somebody wrote, suggested by a model that has read it.
final class ScoutTests: XCTestCase {
    override func setUp() {
        FakeServer.calls = []
        FakeServer.route = nil
    }
    private var router: OpenRouter { OpenRouter(key: "k", session: FakeServer.session, patience: 0) }
    private var jev: Director { Director(key: "k", session: FakeServer.session, patience: 0) }

    /// Twelve pages, of which the first two have no number.
    private static func ferry() -> Manuscript {
        var pages = ["The Last Ferry\nAna Reis", ""]
        for n in 1...10 {
            pages.append(
                "On morning \(n) the harbour was empty when Marta came down with the keys. “He took it,” said her brother — who never took anything but his time. Behind the light-house no. \(n) the fog was coming in."
            )
        }
        pages[2] = "CHAPTER ONE: The Empty Harbour\n" + pages[2]
        pages[7] = "CHAPTER TWO: Fog\n" + pages[7]
        // Runs over to the page after it.
        pages[4] += " She picked up the lantern"
        pages[5] = "and went out on the ice. " + pages[5]
        return Manuscript(
            title: "The Last Ferry", size: PageSize.books[1], pages: pages,
            chapters: [.init(name: "CHAPTER ONE: The Empty Harbour", page: 3), .init(name: "CHAPTER TWO: Fog", page: 8)],
            numbersStartAfter: 2)
    }

    private static func scene(_ page: Int, _ passage: String, _ shows: String, _ worth: Int) -> [String: Any] {
        ["page": page, "passage": passage, "shows": shows, "worth": worth]
    }
    private static let answer: [String: Any] = [
        "title": "The Last Ferry", "author": "Ana Reis", "blurb": "Marta has kept the keys for thirty years.", "ends_on": 11,
        "style": "painted", "letters": "classic",
        "people": [
            ["name": "Marta", "role": "the keeper", "look": "sixty, gray braid, green oilskin coat"],
            ["name": "Rui", "role": "her brother", "look": "a thin man with a cap"],
        ],
        "scenes": [
            // The wrong page, other marks around it, and words on two pages.
            scene(9, "He took it, said her brother, who never took anything", "Rui sits on the harbour wall.", 3),
            scene(5, "She picked up the lantern and went out on the ice", "Marta walks over the ice with a lantern.", 1),
            scene(7, "The whale looked at her with one calm eye", "A whale beside the pier.", 2),
        ],
        "covers": [
            ["shows": "Marta from behind, looking at the fog.", "promises": "Somebody waits.", "worth": 2],
            ["shows": "An empty mooring with a cut rope.", "promises": "Something is gone.", "worth": 1],
        ],
    ]
    private static func chat(_ content: [String: Any]) -> Any {
        let text = String(decoding: try! JSONSerialization.data(withJSONObject: content), as: UTF8.self)
        return ["choices": [["message": ["role": "assistant", "content": text]]], "usage": ["cost": 0.31]]
    }

    func testABookIsReadByNobodyWhoKeepsIt() async throws {
        FakeServer.answer = { _, _ in (200, [:], Self.chat(Self.answer)) }
        let book = Self.ferry()
        let (ideas, cost) = try await Scout(router).read(book, wishes: "Nothing with boats.")
        XCTAssertEqual(cost, 0.31)
        XCTAssertEqual(ideas.title, "The Last Ferry")
        XCTAssertEqual(ideas.author, "Ana Reis")
        XCTAssertEqual(ideas.end, 11)
        XCTAssertEqual(ideas.style, .painted)
        XCTAssertEqual(ideas.titles, .classic)
        XCTAssertEqual(ideas.people.map(\.name), ["MARTA", "RUI"])
        XCTAssertEqual(ideas.people[0].look, "sixty, gray braid, green oilskin coat")

        let call = try XCTUnwrap(FakeServer.calls.first)
        let provider = try XCTUnwrap(call.body["provider"] as? [String: Any])
        XCTAssertEqual(provider["zdr"] as? Bool, true)
        XCTAssertEqual(provider["data_collection"] as? String, "deny")
        XCTAssertEqual(provider["require_parameters"] as? Bool, true)
        let said = try XCTUnwrap((call.body["messages"] as? [[String: String]])?.last?["content"])
        for part in ["Nothing with boats.", "[3] CHAPTER ONE", "[12] On morning 10", "“The Last Ferry”"] {
            XCTAssertTrue(said.contains(part), part)
        }
        XCTAssertFalse(said.contains("[2]"), "empty pages say nothing")
        XCTAssertFalse(said.contains("too long to send"))

        // Nobody who would promise that: the writer hears about it, and it isn’t asked again without.
        FakeServer.calls = []
        FakeServer.answer = { _, _ in (404, [:], ["error": ["message": "No endpoints found."]]) }
        do {
            _ = try await Scout(router).read(book)
            XCTFail("it has to say so")
        } catch {
            XCTAssertEqual(error as? AIFailure, .kept(router.textModel))
            XCTAssertTrue(error.localizedDescription.contains("promises not to keep your book"))
        }
        XCTAssertEqual(FakeServer.calls.count, 1)
    }

    func testWhatItQuotesIsLookedUp() async throws {
        FakeServer.answer = { _, _ in (200, [:], Self.chat(Self.answer)) }
        let (ideas, _) = try await Scout(router).read(Self.ferry())
        XCTAssertEqual(ideas.scenes.map(\.page), [5, 7, 9], "in the order of the book")
        XCTAssertEqual(ideas.scenes.map(\.doubts), [[], [.made], []], "there is no whale in it")
        XCTAssertEqual(ideas.scenes[0].shows, "Marta walks over the ice with a lantern.")
        // The best first, and none there is a doubt about.
        XCTAssertEqual(ideas.best(2), [ideas.scenes[0].id, ideas.scenes[2].id])
        XCTAssertEqual(ideas.favorites.filter { id in ideas.covers.contains { $0.id == id } }.first, ideas.covers[1].id)

        let index = Manuscript.Index(Self.ferry())
        XCTAssertEqual(index.page(saying: "behind the LIGHTHOUSE no. 7", near: 3), 9, "found, though it is somewhere else")
        XCTAssertEqual(index.page(saying: "the harbour was empty … the fog was coming in", near: 6), 6)
        XCTAssertNil(index.page(saying: "the harbour was empty … and then it snowed", near: 6))
        XCTAssertNil(index.page(saying: "", near: 1))
        XCTAssertEqual(index.page(saying: "the harbour was empty", near: 400), 12, "a page there isn’t is no reason to fall over")
    }

    func testAskingForMore() async throws {
        FakeServer.answer = { _, _ in (200, [:], Self.chat(Self.answer)) }
        var (ideas, _) = try await Scout(router).read(Self.ferry())
        ideas.people[0].look = "seventy, in a red coat"
        let first = ideas.scenes.map(\.id)
        var more = Self.answer
        more["blurb"] = "Something else."
        more["scenes"] = [
            Self.scene(4, "the harbour was empty when Marta came down", "An empty harbour at dawn.", 1),
            Self.scene(5, "She picked up the lantern and went out on the ice", "Marta walks over the ice with a lantern!", 2),
        ]
        FakeServer.answer = { _, _ in (200, [:], Self.chat(more)) }
        let (new, _) = try await Scout(router).read(Self.ferry(), besides: ideas)
        let asked = try XCTUnwrap((FakeServer.calls.last?.body["messages"] as? [[String: String]])?.last?["content"])
        for part in ["- A whale beside the pier.", "- An empty mooring with a cut rope.", "- MARTA: seventy, in a red coat"] {
            XCTAssertTrue(asked.contains(part), part)
        }
        ideas.add(new)
        XCTAssertEqual(ideas.scenes.map(\.page), [4, 5, 7, 9], "one is new, and none is there twice")
        XCTAssertEqual(ideas.scenes.filter { first.contains($0.id) }.map(\.id), first)
        XCTAssertEqual(ideas.covers.count, 2)
        XCTAssertEqual(ideas.people.map(\.look), ["seventy, in a red coat", "a thin man with a cap"])
        XCTAssertEqual(ideas.blurb, "Marta has kept the keys for thirty years.")
    }

    /// A plan takes only so much at once. What is sent then comes from everywhere, and the model is told.
    func testALongBookIsSentInParts() {
        var book = Self.ferry()
        book.pages = (1...300).map { n in "Page \(n). " + String(repeating: "The fog came in over the harbour. ", count: 50) }
        book.chapters = stride(from: 1, to: 300, by: 30).map { .init(name: "Chapter \($0)", page: $0) }
        let all = book.told(in: 3_000_000)
        XCTAssertEqual(all.pages, 300)
        XCTAssertTrue(all.text.hasPrefix("[1] Page 1. "))

        let some = book.told(in: 48_000)
        XCTAssertLessThanOrEqual(some.text.utf8.count, 48_000)
        XCTAssertGreaterThan(some.text.utf8.count, 44_000)
        let sent = some.text.matches(of: #/\[(\d+)\] Page/#).compactMap { Int($0.1) }
        XCTAssertEqual(sent.count, some.pages)
        XCTAssertEqual(sent, sent.sorted())
        for n in [1, 2, 3, 300, 31, 151, 271] { XCTAssertTrue(sent.contains(n), "page \(n)") }
        let gaps = zip(sent, sent.dropFirst()).map { $1 - $0 }
        XCTAssertLessThan(gaps.max() ?? 0, 40, "nothing large is left out: \(sent)")
        XCTAssertTrue(Scout.request(book, wishes: "", besides: nil, most: 48_000).text.contains("so you get \(some.pages) of its pages"))

        // One page more than it can take is no reason to send nothing.
        book.pages = [String(repeating: "a", count: 60_000), "The end."]
        XCTAssertEqual(book.told(in: 48_000).text, "[2] The end.\n\n")
    }

    func testWhatItCostsIsSaidBefore() throws {
        var book = Self.ferry()
        // A novel of 100,000 words.
        book.pages = Array(repeating: String(repeating: "harbour ", count: 250).trimmingCharacters(in: .whitespaces), count: 400)
        let price = try XCTUnwrap(Scout.price(of: book, with: "anthropic/claude-sonnet-5.6"))
        XCTAssertEqual(price, 0.51, accuracy: 0.03)
        XCTAssertLessThan(try XCTUnwrap(Scout.price(of: book, with: "anthropic/claude-haiku-5.5")), price / 3)
        XCTAssertNil(Scout.price(of: book, with: "somebody/else"))
    }

    func testJevPutsTheBestFirst() async throws {
        FakeServer.answer = { _, _ in (200, [:], Self.chat(Self.answer)) }
        let (ideas, _) = try await Scout(router).read(Self.ferry())
        FakeServer.calls = []
        FakeServer.answer = { _, _ in
            (
                200, [:],
                [
                    "answers": [
                        "worth0": ["type": "score", "score": 2.9, "confidence": 0.8], "worth1": ["type": "score", "score": 1.0],
                        "worth2": ["type": "score", "score": 2.1], "tells0": ["type": "noul", "noul": 0.8],
                        "tells1": ["type": "noul", "noul": 0.1], "tells2": ["type": "noul", "noul": 0.2],
                        "differs0": ["type": "noul", "noul": 0.1], "differs2": ["type": "noul", "noul": 0.1],
                        "cover": ["type": "choice", "choice": "cover0", "probabilities": ["cover0": 0.7, "cover1": 0.3]],
                    ]
                ]
            )
        }
        let weighed = try await jev.weigh(ideas, for: Self.ferry())
        XCTAssertEqual(weighed.scenes.map(\.doubts), [[.tells], [.made], []])
        XCTAssertEqual(weighed.best(5), [ideas.scenes[2].id], "what gives away the end is left for the writer to choose")
        XCTAssertEqual(weighed.favorites.first { id in ideas.covers.contains { $0.id == id } }, ideas.covers[0].id)

        let body = try XCTUnwrap(FakeServer.calls.first?.body)
        let questions = try XCTUnwrap(body["questions"] as? [String: [String: Any]])
        XCTAssertEqual(questions.count, 10)
        XCTAssertEqual(questions["worth0"]?["type"] as? String, "score")
        XCTAssertEqual((questions["worth0"]?["criteria"] as? [String])?.count, 4)
        let state = try XCTUnwrap(body["state"] as? [String: Any])
        let ending = try XCTUnwrap(state["ending"] as? String)
        XCTAssertTrue(ending.contains("On morning 9") && !ending.contains("On morning 10"), "the story ends on page 11")

        // One scene and one cover leave nothing to choose between, but the scene can still say too much.
        var one = ideas
        one.covers = [ideas.covers[0]]
        FakeServer.calls = []
        _ = try await jev.weigh(one, for: Self.ferry())
        XCTAssertNil((FakeServer.calls.first?.body["questions"] as? [String: Any])?["cover"])
        FakeServer.calls = []
        let none = try await jev.weigh(Ideas(), for: Self.ferry())
        XCTAssertEqual(none, Ideas())
        XCTAssertTrue(FakeServer.calls.isEmpty)
    }

    // MARK: What is made of it

    private func planned() -> Comic {
        var c = Comic(size: PageSize.books[1])
        c.title = "The Last Ferry"
        c.author = "Ana Reis"
        c.style.titles = .classic
        c.volume = Volume(pages: 354)
        c.cast = [
            CastMember(name: "MARTA", look: "a green coat", role: "the keeper"),
            CastMember(name: "RUI", look: "a cap", role: "her brother"),
        ]
        return c
    }
    private let chosen = Commission(
        scenes: [
            .init(page: 9, shows: "Marta on the\nice."), .init(page: 4, shows: "An empty harbour."), .init(shows: "A seagull."), .init(),
        ],
        cover: "Marta from behind, looking at the fog.", blurb: "Marta has kept the keys for thirty years.")

    func testAPageForEveryPicture() throws {
        let store = AssetStore()
        let c = planned().commissioned(chosen, for: Self.ferry(), store: store)
        XCTAssertEqual(c.pages.map(\.role), [.cover, nil, nil, nil, .back])
        let notes = c.pages.flatMap { $0.root.panels.map(\.note) }
        XCTAssertEqual(
            notes,
            [
                "Marta from behind, looking at the fog.", "For page 2. An empty harbour.", "For page 7. Marta on the ice.", "A seagull.",
                "",
            ], "by the numbers that are printed there")
        XCTAssertEqual(Script(parsing: c.script).pages.count, 3)
        XCTAssertEqual(c.cast.map(\.name), ["MARTA"], "nobody who isn’t in it")
        for p in c.pages { XCTAssertTrue(p.root.panels.allSatisfy { $0.bleeds && $0.border == .none }) }
        XCTAssertTrue(c.pages.allSatisfy { $0.figures.isEmpty })
        XCTAssertTrue(c.pages[0].elements.compactMap(\.words).joined(separator: " ").contains("Ferry"))
        XCTAssertEqual(c.pages[4].elements.compactMap(\.words), [chosen.blurb])
        XCTAssertEqual(c.style.look, .original)
        XCTAssertEqual(try ComicPackage.decode(ComicPackage.encode(c)), c)

        // What an image model is asked for: every page, and the cover when somebody wants that. Not the back.
        XCTAssertEqual(c.jobs().map(\.page), [1, 2, 3])
        let all = c.jobs { i, p in c.pages[i].isEmpty(p.panel) }
        XCTAssertEqual(all.map(\.page), [0, 1, 2, 3])
        XCTAssertEqual(c.purpose(of: all[0]), .cover(ofBook: true))
        XCTAssertEqual(c.purpose(of: all[1]), .page(inBlack: true))

        // Without a cover there isn’t one, and with actors nothing is left empty.
        XCTAssertEqual(planned().commissioned(.init(scenes: chosen.scenes), for: Self.ferry(), store: store).pages.count, 3)
        let staged = planned().commissioned(chosen, for: Self.ferry(), staged: true, store: store)
        XCTAssertEqual(staged.pages.count, 5)
        XCTAssertEqual(staged.pages[2].figures.compactMap(\.who), ["MARTA"])
        XCTAssertEqual(staged.pages[0].root.panels[0].note, chosen.cover)
        XCTAssertFalse(staged.pages[0].figures.isEmpty)

        // An ebook has nothing but a front, and nobody prints it in black.
        var ebook = planned()
        ebook.volume = nil
        ebook = ebook.commissioned(chosen, for: Self.ferry(), store: store)
        XCTAssertEqual(ebook.pages.map(\.role), [.cover, nil, nil, nil])
        XCTAssertEqual(ebook.purpose(of: ebook.jobs()[0]), .page(inBlack: false))
    }

    func testWhatIsChosenIsCounted() {
        let cast = planned().cast
        XCTAssertEqual(chosen.count, 4, "three scenes that say something, and the cover")
        XCTAssertEqual(chosen.people(of: cast).map(\.name), ["MARTA"])
        XCTAssertEqual(Commission(scenes: [.init()], cover: "").count, 0, "nobody has said yet what goes there")
        XCTAssertEqual(Commission(cover: "Rui, asleep in the boat").people(of: cast).map(\.name), ["RUI"])
        XCTAssertEqual(Commission(scenes: [.init(shows: "A ruin.")]).people(of: cast), [], "a name is a whole word")
    }

    func testAPictureForABookIsNoPanel() async throws {
        let png = Exporter.png(TestArt.plain(width: 32, height: 48))!
        FakeServer.answer = { _, _ in (200, [:], ["data": [["b64_json": png.base64EncodedString()]]]) }
        let store = AssetStore()
        var c = planned().commissioned(chosen, for: Self.ferry(), store: store)
        var studio = Studio(router, style: .painted, going: c, store)
        for job in c.jobs(where: { i, p in c.pages[i].isEmpty(p.panel) }) {
            let id = try await studio.draw(job, of: c, store)
            c.hang(try XCTUnwrap(id), job, in: .painted, store: store)
        }
        let asked = FakeServer.calls.map { $0.body["prompt"] as? String ?? "" }
        XCTAssertEqual(asked.count, 4)
        XCTAssertTrue(asked[0].contains("on the front of a book") && asked[0].contains("top two fifths calm"), asked[0])
        XCTAssertTrue(asked[0].contains("rich but restrained color"))
        XCTAssertTrue(asked[2].hasPrefix("An illustration for a page of a book. It shows: Marta on the ice."), asked[2])
        XCTAssertTrue(asked[2].contains("a green coat") && asked[2].contains("only black, white and grays"))
        XCTAssertTrue(asked[2].contains("earlier pictures of the same book") && !asked[2].contains("colors and drawing style"), asked[2])
        for a in asked {
            XCTAssertFalse(a.contains("comic"), a)
            XCTAssertFalse(a.contains("page 7"), "a number would end up in the picture")
        }
        for call in FakeServer.calls {
            XCTAssertEqual(call.body["aspect_ratio"] as? String, "2:3")
            XCTAssertEqual(call.body["resolution"] as? String, "2K")
            XCTAssertEqual((call.body["provider"] as? [String: String])?["data_collection"], "deny")
        }
        // A panel of a comic is asked for the way it always was.
        FakeServer.calls = []
        _ = try await Illustrator(router).draw("Olga on a pier", style: .clear, cast: [], aspect: 1.7)
        XCTAssertEqual(Set(FakeServer.calls[0].body.keys), ["model", "prompt", "aspect_ratio", "n"])
        // And one that doesn’t know about pixels isn’t told.
        var other = router
        other.imageModel = "openai/gpt-image-2.6-flare"
        FakeServer.calls = []
        _ = try await Illustrator(other).draw("A pier", style: .painted, cast: [], aspect: 0.66, for: .page(inBlack: false))
        XCTAssertNil(FakeServer.calls[0].body["resolution"])
    }

    func testOtherPaperTakesOtherPages() {
        var book = Self.ferry()
        book.size = .letter
        book.pages = Array(repeating: String(repeating: "word ", count: 500), count: 200)
        XCTAssertEqual(book.length(printedIn: .letter), 200, "as it is")
        let pocket = book.length(printedIn: PageSize.books[0])
        let large = book.length(printedIn: PageSize.books[2])
        XCTAssertGreaterThan(pocket, large)
        XCTAssertEqual(Double(large), 290, accuracy: 20)
        book.pages = ["Once."]
        XCTAssertEqual(book.length(printedIn: PageSize.books[2]), 24, "nobody binds less")
        XCTAssertEqual(Self.ferry().printed(9), 7)
        XCTAssertNil(Self.ferry().printed(2))
        XCTAssertEqual(Self.ferry().file(7), 9)
        XCTAssertNil(Self.ferry().file(70))
        XCTAssertEqual(Self.ferry().chapter(at: 7)?.page, 3)
    }
}
