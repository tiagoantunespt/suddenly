import CoreGraphics
import CoreText
import XCTest

@testable import ComicCore

final class LetteringTests: XCTestCase {
    override class func setUp() { LetteringFonts.register() }

    func testFontsCoverWesternEuropeanText() {
        for family in ["Suddenly Letters", "Suddenly Boom"] {
            let font = LetteringFonts.font(family, size: 12)
            XCTAssertEqual(CTFontCopyFamilyName(font) as String, family)
            let text = Array("ABCXYZ ÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖØÙÚÛÜŒÆ0123456789.,!?…-–—'\"“”‘’&()¿¡♥♪".utf16)
            var glyphs = [CGGlyph](repeating: 0, count: text.count)
            XCTAssertTrue(CTFontGetGlyphsForCharacters(font, text, &glyphs, text.count), family)
        }
    }

    func testCapitals() {
        XCTAssertFalse(LetteringRules.capitals("straße", alternates: false).contains("ß"))
        XCTAssertEqual(LetteringRules.capitals("não é aí", alternates: false), "NÃO É AÍ")
    }

    func testBalloonsGrowWithTheirWords() {
        let style = ComicStyle()
        var last: CGFloat = 0
        for n in [1, 4, 12, 30, 60] {
            let t = BalloonText(Balloon(text: Array(repeating: "comic", count: n).joined(separator: " "), center: .zero), style: style)
            let area = t.body.width * t.body.height
            XCTAssertGreaterThan(area, last)
            last = area
            XCTAssertLessThan(t.body.width / t.body.height, 5.5, "\(n) words")
            XCTAssertLessThanOrEqual(t.lines.map(\.width).max() ?? 0, t.body.width)
        }
    }

    func testChosenWidthIsRespected() {
        let t = BalloonText(
            Balloon(text: "The quick brown fox jumps over the lazy dog and goes home", center: .zero, width: 90), style: ComicStyle())
        // Lines only break between words, so the nearest good shape wins.
        XCTAssertEqual(t.body.width, 90, accuracy: 14)
        XCTAssertGreaterThan(t.lines.count, 3)
    }

    func testEmptyAndEndlessTextAreSurvivable() {
        for text in ["", " ", "***", "*", String(repeating: "A", count: 300), "a\n\nb", "🙂🙃"] {
            let t = BalloonText(Balloon(text: text, center: .zero), style: ComicStyle())
            XCTAssertTrue(t.body.width.isFinite && t.body.height > 0 && t.body.width > 0, text)
            _ = BalloonArt(Balloon(kind: .thought, text: text, center: .zero, tails: [Tail(tip: .zero)]), style: ComicStyle())
        }
    }

    func testEmphasis() {
        let runs = LetteringRules.runs("I *mean* it")
        XCTAssertEqual(runs.map(\.text).joined(), "I mean it")
        XCTAssertEqual(runs.filter(\.stressed).map(\.text), ["mean"])
    }

    func testTailsReachTheirTips() {
        for kind in Balloon.Kind.allCases where kind != .caption {
            for angle in stride(from: 0.0, to: 6.2, by: 0.5) {
                let tip = CGPoint(x: 200 + cos(angle) * 150, y: 200 + sin(angle) * 150)
                let art = BalloonArt(
                    Balloon(kind: kind, text: "Over here!", center: CGPoint(x: 200, y: 200), tails: [Tail(tip: tip)]), style: ComicStyle())
                let near =
                    kind == .thought
                    ? art.puffs.contains { $0.insetBy(dx: -14, dy: -14).contains(tip) }
                    : art.outline.boundingBoxOfPath.insetBy(dx: -1, dy: -1).contains(tip)
                XCTAssertTrue(near, "\(kind) at \(angle)")
            }
        }
    }

    // MARK: Placing balloons

    private func lettered(_ lines: [Script.Line], faces: [CGRect], rightToLeft: Bool = false) -> (
        Comic, PageLayout.PlacedPanel, [Balloon], [SoundEffect]
    ) {
        var comic = Comic(size: PageSize(name: "Test", width: 420, height: 320))
        comic.style.margin = 10
        comic.style.rightToLeft = rightToLeft
        let store = AssetStore()
        let id = store.add(TestArt.plain(width: 800, height: 600))!
        store.setScene(SceneInfo(faces: faces.map { .init(box: $0, mouth: CGPoint(x: $0.midX, y: $0.minY + $0.height * 0.78)) }), for: id)
        comic.pages = [Page(root: .panel(Panel(picture: Picture(asset: id))))]
        let p = comic.layout(comic.pages[0]).panels[0]
        let out = AutoLetterer(comic, store: store).letter(p, lines)
        return (
            comic, p,
            out.compactMap {
                if case .balloon(let b) = $0 { return b }
                return nil
            },
            out.compactMap {
                if case .effect(let e) = $0 { return e }
                return nil
            }
        )
    }

    private func rect(_ b: Balloon, _ c: Comic) -> CGRect { CGRect(center: b.center, size: BalloonText(b, style: c.style).body) }

    func testBalloonsStayOffFacesAndInOrder() {
        let faces = [CGRect(x: 0.12, y: 0.42, width: 0.2, height: 0.3), CGRect(x: 0.62, y: 0.40, width: 0.2, height: 0.3)]
        let (comic, p, balloons, _) = lettered(
            [
                .init(.balloon(.caption), text: "Day forty."),
                .init(.balloon(.speech), speaker: "MIA", text: "Are we there yet?"),
                .init(.balloon(.speech), speaker: "REX", text: "You asked me that yesterday."),
            ], faces: faces)
        XCTAssertEqual(balloons.count, 3)
        let rects = balloons.map { rect($0, comic) }
        let picture = p.panel.picture!
        let room = PageRenderer.pictureRect(p)
        for (i, r) in rects.enumerated() {
            XCTAssertTrue(p.bounds.insetBy(dx: -1, dy: -1).contains(r), "balloon \(i) leaves the panel")
            for f in faces {
                XCTAssertTrue(
                    r.intersection(picture.pageRect(f, size: CGSize(width: 800, height: 600), in: room)).area < 1,
                    "balloon \(i) covers a face")
            }
            for j in 0..<i { XCTAssertLessThan(r.insetBy(dx: 1, dy: 1).intersection(rects[j]).area, 1, "balloons \(i) and \(j) overlap") }
        }
        XCTAssertLessThan(rects[0].midY, p.bounds.midY)
        // Each tail points at its own speaker.
        XCTAssertLessThan(balloons[1].tails[0].tip.x, p.bounds.midX)
        XCTAssertGreaterThan(balloons[2].tails[0].tip.x, p.bounds.midX)
        XCTAssertTrue(balloons[0].tails.isEmpty)
    }

    func testRightToLeftComicsStartOnTheRight() {
        let faces = [CGRect(x: 0.12, y: 0.5, width: 0.2, height: 0.3), CGRect(x: 0.62, y: 0.5, width: 0.2, height: 0.3)]
        let (_, p, balloons, _) = lettered(
            [.init(.balloon(.speech), speaker: "A", text: "First."), .init(.balloon(.speech), speaker: "B", text: "Second.")], faces: faces,
            rightToLeft: true)
        XCTAssertGreaterThan(balloons[0].tails[0].tip.x, p.bounds.midX)
        XCTAssertGreaterThan(balloons[0].center.x, balloons[1].center.x)
    }

    func testOneSpeakersLinesAreJoined() {
        let (_, _, balloons, effects) = lettered(
            [
                .init(.balloon(.speech), speaker: "MIA", text: "It's only me."),
                .init(.balloon(.speech), speaker: "MIA", text: "I walked here. All of it."),
                .init(.effect, text: "WADDLE"),
            ], faces: [CGRect(x: 0.4, y: 0.55, width: 0.2, height: 0.3)])
        XCTAssertEqual(balloons[1].joinedTo, balloons[0].id)
        XCTAssertEqual(balloons[0].tails.count + balloons[1].tails.count, 1)
        XCTAssertLessThan(balloons[0].center.distance(to: balloons[1].center), 130)
        XCTAssertEqual(effects.count, 1)
    }

    func testCrowdedPanelsUseSmallerLettering() {
        let talk = (0..<7).map {
            Script.Line(
                .balloon(.speech), speaker: $0 % 2 == 0 ? "A" : "B",
                text: "There is a great deal to say about this and I intend to say every last bit of it.")
        }
        let (comic, p, balloons, _) = lettered(talk, faces: [])
        XCTAssertEqual(balloons.count, 7)
        XCTAssertLessThan(balloons[0].scale, 1)
        for b in balloons { XCTAssertTrue(p.bounds.insetBy(dx: -2, dy: -2).contains(rect(b, comic))) }
    }
}

final class TypingTests: XCTestCase {
    func testTheInsertionPointFollowsTheText() {
        let text = "I walked here. *All* of it."
        for kind in [Balloon.Kind.speech, .caption, .shout] {
            let t = BalloonText(Balloon(kind: kind, text: text, center: .zero), style: ComicStyle())
            let left = kind == .caption
            XCTAssertGreaterThan(t.lines.count, kind == .caption ? 0 : 1)
            for i in 0...text.utf16.count {
                let c = t.caret(at: i, leftAligned: left)
                XCTAssertLessThanOrEqual(abs(c.x), t.body.width / 2, "\(kind) at \(i)")
                // Clicking where the insertion point is drawn puts it back there, give or take an invisible star or a line break.
                XCTAssertLessThanOrEqual(abs(t.position(near: c, leftAligned: left) - i), 1, "\(kind) at \(i)")
            }
        }
    }

    func testStarsThatAreNotStress() {
        XCTAssertEqual(LetteringRules.runs("5 * 3 * 2").map(\.text), ["5 * 3 * 2"])
        XCTAssertEqual(LetteringRules.runs("**").map(\.text).joined(), "**")
        XCTAssertEqual(LetteringRules.runs("a*b").map(\.text), ["a*b"])
    }
}
