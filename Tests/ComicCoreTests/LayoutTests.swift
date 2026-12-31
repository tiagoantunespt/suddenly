import CoreGraphics
import XCTest

@testable import ComicCore

final class LayoutTests: XCTestCase {
    private func assertTidy(_ page: Page, in comic: Comic, _ note: String, file: StaticString = #filePath, line: UInt = #line) {
        let panels = comic.layout(page).panels
        for p in panels {
            XCTAssertGreaterThan(p.outline.area, 400, "\(note): sliver", file: file, line: line)
            XCTAssertTrue(comic.frame.insetBy(dx: -0.01, dy: -0.01).contains(p.bounds), "\(note): leaves the page", file: file, line: line)
        }
        for i in panels.indices {
            for j in panels.indices where j > i {
                // Sample points: no spot on the page belongs to two panels.
                let c = panels[i].outline.centroid
                XCTAssertFalse(panels[j].outline.contains(c), "\(note): panels overlap", file: file, line: line)
            }
        }
    }

    func testEveryTemplateHasThePanelsItPromises() {
        for size in PageSize.all {
            let comic = Comic(size: size)
            for t in LayoutTemplate.suited(to: size) {
                let page = Page(root: t.make(size: comic.frame.size, gutter: comic.style.gutter))
                XCTAssertEqual(page.root.panels.count, t.count, "\(t.name) on \(size.name)")
                assertTidy(page, in: comic, "\(t.name) on \(size.name)")
            }
        }
    }

    func testPanelsComeOutEven() {
        let comic = Comic(size: PageSize.all[0])
        let t = LayoutTemplate.all.first { $0.name == "Nine panel" }!
        let sizes = comic.layout(Page(root: t.make(size: comic.frame.size, gutter: comic.style.gutter))).panels.map(\.bounds.size)
        for s in sizes {
            XCTAssertEqual(s.width, sizes[0].width, accuracy: 0.01)
            XCTAssertEqual(s.height, sizes[0].height, accuracy: 0.01)
        }
    }

    func testCuttingAPanelLeavesTheRestAlone() throws {
        let comic = Comic(size: PageSize.all[0])
        var page = Page(root: LayoutTemplate.all.first { $0.name == "Two tiers" }!.make(size: comic.frame.size, gutter: 9))
        let before = comic.layout(page).panels
        let target = before[0]
        let b = target.polygon.bounds
        let cut = try XCTUnwrap(Cut(from: CGPoint(x: b.midX - 30, y: b.minY), to: CGPoint(x: b.midX + 30, y: b.maxY), in: b))
        page.root.replacePanel(target.id, with: .cut(cut, .panel(target.panel), .panel(Panel())))
        let after = comic.layout(page).panels
        XCTAssertEqual(after.count, 3)
        XCTAssertEqual(after.last?.polygon.area ?? 0, before[1].polygon.area, accuracy: 0.01)
        XCTAssertEqual(
            after[0].polygon.area + after[1].polygon.area, target.polygon.area, accuracy: target.polygon.area * 0.08,
            "only the gutter goes missing")
        assertTidy(page, in: comic, "after a cut")

        page.root.removePanel(after[1].id)
        XCTAssertEqual(comic.layout(page).panels.map(\.id), before.map(\.id))
    }

    func testPagesSurviveBeingSaved() throws {
        var comic = Comic(title: "Ça va?", size: PageSize.all[1])
        comic.pages = [
            Page(
                root: LayoutTemplate.all.first { $0.name == "Chase" }!.make(size: comic.frame.size, gutter: 9),
                elements: [
                    .balloon(
                        Balloon(kind: .shout, text: "OLÁ *mundo*!", center: CGPoint(x: 40, y: 50), tails: [Tail(tip: CGPoint(x: 9, y: 9))])),
                    .effect(EffectPreset.all[1].effect("BUM!", at: CGPoint(x: 100, y: 120))),
                ])
        ]
        XCTAssertEqual(try ComicPackage.decode(ComicPackage.encode(comic)), comic)
    }

    func testPhotosAreSharedOutAndInOrder() {
        XCTAssertEqual(SmartLayout.pageSizes(for: 0), [])
        for n in 1...60 {
            for wide in [true, false] {
                let sizes = SmartLayout.pageSizes(for: n, wide: wide)
                XCTAssertEqual(sizes.reduce(0, +), n)
                XCTAssertTrue(sizes.allSatisfy { (1...6).contains($0) }, "\(n) photos: \(sizes)")
            }
        }
    }

    func testSmartLayoutCropsLessThanAGrid() {
        let comic = Comic(size: PageSize.all[0])
        let aspects: [CGFloat] = [1.5, 0.67, 0.67, 1.5, 1]
        func kept(_ root: PanelNode) -> CGFloat {
            let panels = comic.layout(Page(root: root)).panels
            return zip(panels, aspects).map { p, a in
                let b = p.bounds.width / p.bounds.height
                return min(a / b, b / a)
            }.reduce(0, +) / CGFloat(aspects.count)
        }
        let smart = SmartLayout.arrange(aspects, size: comic.frame.size, gutter: 9)
        XCTAssertEqual(smart.panels.count, 5)
        XCTAssertGreaterThan(kept(smart), 0.8)
        for t in LayoutTemplate.all where t.count == 5 {
            XCTAssertGreaterThanOrEqual(kept(smart) + 0.001, kept(t.make(size: comic.frame.size, gutter: 9)), t.name)
        }
        assertTidy(Page(root: SmartLayout.arrange(aspects, size: comic.frame.size, gutter: 9, dynamic: true)), in: comic, "dynamic")
    }

    func testPicturesStayPutWhenAPanelIsCut() {
        let size = CGSize(width: 1000, height: 600)
        let room = CGRect(x: 50, y: 40, width: 300, height: 200)
        let half = CGRect(x: 50, y: 40, width: 145, height: 200)
        let before = Picture(asset: "a", center: CGPoint(x: 0.5, y: 0.5), zoom: 1.4)
        let a = before.placement(of: size, in: room)
        let b = before.kept(at: a, size: size, in: half).placement(of: size, in: half)
        XCTAssertEqual(a.width, b.width, accuracy: 0.5)
        XCTAssertEqual(a.minX, b.minX, accuracy: 0.5)
        XCTAssertEqual(a.minY, b.minY, accuracy: 0.5)
    }

    func testACutMayStartOutsideThePanel() throws {
        let comic = Comic(size: PageSize(name: "T", width: 400, height: 600))
        let b = LayoutTemplate.Builder(size: comic.frame.size, gutter: 10)
        let page = Page(root: b.rows([1, 1], [{ _ in .panel(Panel()) }, { _ in .panel(Panel()) }]))
        let l = comic.layout(page)
        XCTAssertEqual(l.panel(crossedBy: CGPoint(x: 100, y: 2), CGPoint(x: 120, y: 330))?.id, l.panels[0].id)
        XCTAssertEqual(l.panel(crossedBy: CGPoint(x: 2, y: 450), CGPoint(x: 398, y: 470))?.id, l.panels[1].id)
        XCTAssertNil(l.panel(crossedBy: CGPoint(x: 1, y: 1), CGPoint(x: 1, y: 590)))
    }
}
