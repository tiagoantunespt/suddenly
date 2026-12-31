import CoreGraphics
import XCTest

@testable import ComicCore

final class SampleTests: XCTestCase {
    func testTheScriptIsReadAsWritten() {
        let s = Script(parsing: SampleComic.script)
        XCTAssertEqual(s.title, "The Keeper")
        XCTAssertEqual(s.pages.map(\.panels.count), [5, 4])
        XCTAssertEqual(s.lineCount, 10)
    }

    func testEveryPanelHasAPictureAndEveryLineABalloon() {
        let (comic, store) = SampleComic.make()
        XCTAssertEqual(comic.pages.map { $0.root.panels.count }, [5, 4])
        XCTAssertTrue(comic.pages.allSatisfy { $0.root.panels.allSatisfy { p in p.picture.map { store.data($0.asset) != nil } ?? false } })
        XCTAssertEqual(comic.pages.reduce(0) { $0 + $1.elements.count }, 10)
        for page in comic.pages {
            for case .balloon(let b) in page.elements {
                XCTAssertTrue(comic.bounds.contains(BalloonArt(b, style: comic.style).bounds), "“\(b.text)” runs off the paper")
            }
        }
    }

    func testWhoIsWhoSurvivesSaving() throws {
        let (comic, store) = SampleComic.make()
        let (again, reread) = try ComicPackage.read(ComicPackage.wrapper(comic, store: store))
        XCTAssertEqual(again, comic)
        let doorway = try XCTUnwrap(comic.pages[0].root.panels[4].picture?.asset)
        XCTAssertEqual(reread.scene(doorway).faces.compactMap(\.name), ["CAT", "ROBOT"])
        // Lettering the reopened comic gives the same page.
        let script = Script(parsing: again.script)
        let page = AutoLetterer(again, store: reread).letter(again.pages[1], with: script.pages[1])
        XCTAssertEqual(page.elements.map(\.center), comic.pages[1].elements.map(\.center))
    }
}
