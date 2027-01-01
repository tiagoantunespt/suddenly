import XCTest

@testable import ComicCore

final class ScriptTests: XCTestCase {
    let text = """
        Title: The Long Walk

        PAGE ONE
        Panel 1
        Wide shot: the ice at dawn.
        It goes on forever.
        CAPTION: Day forty.
        PENGUIN: Are we *there* yet?
        REX (off-panel, shouting): "KEEP WALKING"
        SFX: KRAKK

        Panel 2 - Close on Penguin.
        Penguin (thinking): He always says that.
        RADIO (radio): Weather at eleven: more of the same.

        Page 2
        MIA: (I think he heard us.)
        """

    func testReadsAScript() {
        let s = Script(parsing: text)
        XCTAssertEqual(s.title, "The Long Walk")
        XCTAssertEqual(s.pages.map(\.panels.count), [2, 1])
        let one = s.pages[0].panels[0]
        let two = s.pages[0].panels[1]
        XCTAssertEqual(one.description, "Wide shot: the ice at dawn. It goes on forever.")
        XCTAssertEqual(one.lines.map(\.kind), [.balloon(.caption), .balloon(.speech), .balloon(.shout), .effect])
        XCTAssertEqual(one.lines[2].text, "KEEP WALKING")
        XCTAssertTrue(one.lines[2].offPanel)
        XCTAssertEqual(two.description, "Close on Penguin.")
        XCTAssertEqual(two.lines[0], .init(.balloon(.thought), speaker: "PENGUIN", text: "He always says that.", isExplicit: true))
        XCTAssertEqual(two.lines[1].text, "Weather at eleven: more of the same.")
        XCTAssertEqual(s.pages[1].panels[0].lines[0].kind, .balloon(.whisper))
        XCTAssertEqual(s.speakers, ["PENGUIN", "REX", "RADIO", "MIA"])
    }

    func testWritingAndReadingAgainChangesNothing() {
        let once = Script(parsing: text)
        XCTAssertEqual(Script(parsing: once.text).text, once.text)
        XCTAssertEqual(
            Script(parsing: once.text).pages.map { $0.panels.map(\.lines.count) }, once.pages.map { $0.panels.map(\.lines.count) })
    }

    func testOrdinaryWritingIsNotMistakenForDialogue() {
        let s = Script(
            parsing: "Panel 1: Panels of light fall on the floor.\nShe stops. The clock says 6:40.\nThere are two of them: both asleep.")
        XCTAssertEqual(s.pages[0].panels.count, 1)
        XCTAssertTrue(s.pages[0].panels[0].lines.isEmpty)
        XCTAssertTrue(s.pages[0].panels[0].description.contains("6:40"))
    }

    func testAwkwardInput() {
        XCTAssertTrue(Script(parsing: "").pages.isEmpty)
        XCTAssertTrue(Script(parsing: "\n\n   \n").pages.isEmpty)
        XCTAssertEqual(Script(parsing: "ANA: Olá, João! Não é aí.").pages[0].panels[0].lines[0].text, "Olá, João! Não é aí.")
        XCTAssertEqual(Script(parsing: "MIA:").lineCount, 0)
        XCTAssertEqual(Script(parsing: "MIA: One\n    two\n    three").pages[0].panels[0].lines[0].text, "One two three")
    }

    func testTone() {
        XCTAssertEqual(Tone.guess("Look OUT!!"), .shout)
        XCTAssertEqual(Tone.guess("GET DOWN!"), .shout)
        XCTAssertEqual(Tone.guess("(shh)"), .whisper)
        XCTAssertEqual(Tone.guess("Ok!"), .speech)
        XCTAssertEqual(Tone.guess("NASA."), .speech)
    }

    func testEffectsFindTheirStyle() {
        XCTAssertEqual(EffectPreset.best(for: "KRA-KABOOM").sample, "BOOM!")
        XCTAssertEqual(EffectPreset.best(for: "fwoosh").sample, "WHOOSH")
        XCTAssertEqual(EffectPreset.best(for: "Bzzzt").sample, "ZZZAP")
        XCTAssertEqual(EffectPreset.best(for: "qwerty").sample, EffectPreset.all[0].sample)
    }

    func testPagesFitTheirScript() {
        for size in PageSize.all {
            let comic = Comic(size: size)
            for n in 1...12 {
                let page = PageBuilder.page(for: .init(panels: Array(repeating: .init(description: "x"), count: n)), comic: comic)
                XCTAssertEqual(page.root.panels.count, n, "\(n) panels on \(size.name)")
            }
        }
    }

    func testATitleOnTheFirstLine() {
        let titled = Script(parsing: "The Keeper\nby Someone\n\nPAGE 1\nPANEL 1: Night.\nMIA: Hi.")
        XCTAssertEqual(titled.title, "The Keeper")
        XCTAssertEqual(titled.pages.count, 1)
        XCTAssertEqual(titled.pages[0].panels.map(\.description), ["Night."])
        XCTAssertEqual(Script(parsing: "TITLE: Real\nDraft two\nPANEL 1: Night.").title, "Real")
        let loose = Script(parsing: "Two people on a hill.\nMIA: Hi.")
        XCTAssertEqual(loose.title, "")
        XCTAssertEqual(loose.pages[0].panels[0].description, "Two people on a hill.")
        XCTAssertEqual(loose.lineCount, 1)
        XCTAssertEqual(Script(parsing: "Just a thought").pages[0].panels[0].description, "Just a thought")
    }

    func testMarksFollowTheParser() {
        let text = """
            The Keeper

              PAGE 1 - Night
            PANEL 1: A rock. Émile’s 🐈 waits.
            CAPTION: It was *late*.
            Sfx: KLANG

            MIA (thinking): *No* fish, *no* deal.
                None at all.
            """
        let all = text as NSString
        let marks = Script.marks(in: text)
        func words(_ k: ScriptMark.Kind) -> [String] { marks.filter { $0.kind == k }.map { all.substring(with: $0.range) } }
        XCTAssertEqual(words(.title), ["The Keeper"])
        XCTAssertEqual(words(.page), ["PAGE 1 - "])
        XCTAssertEqual(words(.panel), ["PANEL 1: "])
        XCTAssertEqual(words(.description), ["Night", "A rock. Émile’s 🐈 waits."])
        XCTAssertEqual(words(.caption), ["CAPTION:"])
        XCTAssertEqual(words(.effect), ["Sfx:"])
        XCTAssertEqual(words(.speaker), ["MIA (thinking):"])
        XCTAssertEqual(words(.stress), ["*late*", "*No*", "*no*"])
    }

    func testMarksSurviveAnyText() {
        var dice = Dice(7)
        let bits = ["PAGE", "PANEL 2:", "\n", " ", ":", "*", "**", "MIA: ", "🐈", "é", "\t", "\r\n", "(", ")", "SFX:", "\u{2028}", "words"]
        for _ in 0..<400 {
            let text = (0..<Int(dice.next() * 24)).map { _ in bits[Int(dice.next() * Double(bits.count))] }.joined()
            let length = (text as NSString).length
            for m in Script.marks(in: text) { XCTAssertLessThanOrEqual(NSMaxRange(m.range), length, text.debugDescription) }
        }
    }

    func testQuotationMarksGoOnlyWhenTheyAreAroundEverything() {
        func text(_ s: String) -> String? { Script(parsing: "PANEL 1: A room.\n" + s).pages[0].panels[0].lines.first?.text }
        XCTAssertEqual(text("MIA: “Good night, moon.”"), "Good night, moon.")
        XCTAssertEqual(text("MIA: \"Good night, moon.\""), "Good night, moon.")
        XCTAssertEqual(text("CAPTION: “It is never late,” says Grandpa. “It waits.”"), "“It is never late,” says Grandpa. “It waits.”")
        XCTAssertEqual(text("CAPTION: \"Late?\" says Grandpa. \"Never.\""), "\"Late?\" says Grandpa. \"Never.\"")
        XCTAssertEqual(text("CAPTION: “Never,” says Grandpa."), "“Never,” says Grandpa.")
    }
}
