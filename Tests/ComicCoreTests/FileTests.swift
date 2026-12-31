import CoreGraphics
import PDFKit
import XCTest

@testable import ComicCore

enum TestArt {
    /// A landscape with a dark tower on the right.
    static func plain(width w: Int, height h: Int) -> CGImage {
        let c = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 0.55, green: 0.75, blue: 0.95, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.setFillColor(CGColor(srgbRed: 0.35, green: 0.6, blue: 0.3, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h / 3))
        c.setFillColor(CGColor(srgbRed: 0.2, green: 0.1, blue: 0.15, alpha: 1))
        c.fill(CGRect(x: w * 7 / 10, y: h / 5, width: w / 8, height: h / 2))
        return c.makeImage()!
    }
}

final class FileTests: XCTestCase {
    func testOddNumbersNeverStopSaving() throws {
        // What cutting a panel down to nothing used to leave behind.
        let kept = Picture(asset: "a").kept(at: CGRect(x: 0, y: 0, width: 100, height: 100), size: CGSize(width: 50, height: 50), in: .zero)
        XCTAssertTrue(kept.zoom.isFinite && kept.center.x.isFinite && kept.center.y.isFinite)
        var comic = Comic(pages: [Page(root: .panel(Panel(picture: Picture(asset: "a", zoom: .infinity))))])
        comic.style.letteringSize = 11
        XCTAssertEqual(try ComicPackage.decode(ComicPackage.encode(comic)), comic)
    }

    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("suddenly-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func sample() -> (Comic, AssetStore) {
        let store = AssetStore()
        let id = store.add(TestArt.plain(width: 640, height: 480))!
        var comic = Comic(title: "Tom & Ana <3", size: PageSize.all[0])
        comic.pages = SmartLayout.pages(from: [id, id, id], comic: comic, store: store)
        comic.pages[0].elements = [
            .balloon(Balloon(text: "HELLO THERE", center: CGPoint(x: 120, y: 80), tails: [Tail(tip: CGPoint(x: 160, y: 160))])),
            .effect(EffectPreset.all[0].effect(at: CGPoint(x: 300, y: 500))),
        ]
        comic.pages.append(Page(root: .panel(Panel(backdrop: Backdrop(kind: .burst)))))
        return (comic, store)
    }

    func testSavingAgainLeavesThePicturesAlone() throws {
        var (comic, store) = sample()
        let a = folder.appendingPathComponent("A.suddenly")
        let b = folder.appendingPathComponent("B.suddenly")
        let id = try XCTUnwrap(comic.assetIDs.first)
        func inode(_ u: URL) throws -> Int {
            try XCTUnwrap(FileManager.default.attributesOfItem(atPath: u.path)[.systemFileNumber] as? Int)
        }
        var package = try ComicPackage.wrapper(comic, store: store)
        try package.write(to: a, options: .withNameUpdating, originalContentsURL: nil)

        // A change to the words writes the words, and links to the picture that is already on disk.
        comic.title = "Another title"
        package = try ComicPackage.wrapper(comic, store: store, updating: package)
        try package.write(to: b, options: .withNameUpdating, originalContentsURL: a)
        XCTAssertEqual(try inode(a.appendingPathComponent("images/\(id)")), try inode(b.appendingPathComponent("images/\(id)")))
        XCTAssertNotEqual(try inode(a.appendingPathComponent("comic.json")), try inode(b.appendingPathComponent("comic.json")))
        XCTAssertEqual(try ComicPackage.read(b).0, comic)
        XCTAssertEqual(try ComicPackage.read(a).0.title, "Tom & Ana <3", "the earlier version is still whole")

        // A picture that is no longer used goes, and comes back when it is needed again.
        let full = comic
        comic.pages = [Page(root: .panel(Panel()))]
        package = try ComicPackage.wrapper(comic, store: store, updating: package)
        XCTAssertEqual(package.fileWrappers?["images"]?.fileWrappers?.count, 0)
        package = try ComicPackage.wrapper(full, store: store, updating: package)
        XCTAssertEqual(try ComicPackage.read(package).1.data(id), store.data(id))
    }

    func testAComicComesBackAsItWas() throws {
        let (comic, store) = sample()
        let url = folder.appendingPathComponent("A.suddenly")
        try ComicPackage.write(comic, store: store, to: url)
        let (again, files) = try ComicPackage.read(url)
        XCTAssertEqual(again, comic)
        XCTAssertEqual(files.data(comic.assetIDs.first!), store.data(comic.assetIDs.first!), "the original picture is untouched")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.appendingPathComponent("QuickLook/Thumbnail.png").path))
    }

    func testOnlyPicturesInUseAreSaved() throws {
        let (comic, store) = sample()
        let url = folder.appendingPathComponent("B.suddenly")
        _ = store.add(TestArt.plain(width: 50, height: 50))
        try ComicPackage.write(comic, store: store, to: url)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.appendingPathComponent("images").path).count, 1)
    }

    func testDamagedAndNewerFilesExplainThemselves() throws {
        XCTAssertThrowsError(try ComicPackage.decode(Data("{\"formatVersion\": 9}".utf8))) {
            XCTAssertTrue($0.localizedDescription.contains("newer version"))
        }
        XCTAssertThrowsError(try ComicPackage.decode(Data("nope".utf8))) { XCTAssertTrue($0.localizedDescription.contains("damaged")) }
        let empty = folder.appendingPathComponent("C.suddenly")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        XCTAssertThrowsError(try ComicPackage.read(empty))
    }

    static func saved(_ c: Comic) throws -> String { String(decoding: try ComicPackage.encode(c), as: UTF8.self) }

    /// An older Suddenly opens whatever it can show in full, and says it needs an update for anything else.
    func testOlderAppsAreOnlyToldAboutWhatTheyCannotShow() throws {
        let version = { (c: Comic) in try JSONSerialization.jsonObject(with: ComicPackage.encode(c)) as! [String: Any] }
        func check(_ v: Int, _ why: String, line: UInt = #line, _ body: (inout Comic) -> Void) throws {
            var c = Comic(script: "PAGE 1\nPANEL 1: Mia.", cast: [CastMember(name: "MIA", look: "a coat")])
            c.pages = [Page(root: .panel(Panel()))]
            body(&c)
            XCTAssertEqual(try version(c)["formatVersion"] as? Int, v, why, line: line)
            XCTAssertEqual(try ComicPackage.decode(ComicPackage.encode(c)), c, why, line: line)
        }
        try check(1, "as it always was") { _ in }
        try check(1, "an old look") { $0.style.look = .noir }
        try check(1, "a loose sticker") { $0.pages[0].elements = [.sticker(Sticker(asset: "a", center: .zero, width: 9))] }
        for l in [Look.bold, .storybook, .cartoon] { try check(2, "\(l)") { $0.style.look = l } }
        try check(2, "one panel in a new look") { $0.pages[0].root = .panel(Panel(look: .bold)) }
        try check(2, "photos of people") { $0.cast[0].photos = ["a"] }
        try check(2, "an actor") { $0.cast[0].player = .girl }
        try check(2, "a cast sheet") { $0.sheet = CastSheet(asset: "a", style: .clear, names: ["MIA"]) }
        try check(2, "somebody in a panel") {
            $0.pages[0].elements = [
                .sticker(Sticker(asset: "a", center: .zero, width: 9, within: $0.pages[0].root.panels[0].id, who: "MIA"))
            ]
        }
        try check(3, "a cover") { $0.pages[0].role = .cover }
        try check(3, "somebody who made it") { $0.author = "Rosa" }
        try check(3, "a storybook") { $0.style.storybook = Storybook() }
        try check(3, "words under a picture") { $0.pages[0].words = 0.3 }
        try check(3, "words with nothing around them") {
            $0.pages[0].elements = [.balloon(Balloon(kind: .plain, text: "Once", center: .zero))]
        }
        try check(3, "a title like a book's") { $0.style.titles = .classic }
        try check(3, "a cover for a book of its own") { $0.volume = Volume(pages: 354) }
        try check(1, "a sound") { $0.pages[0].elements = [.effect(SoundEffect(text: "BAM!", center: .zero))] }
        for change: (inout SoundEffect) -> Void in [{ $0.allCaps = false }, { $0.bold = false }, { $0.spacing = 0.1 }, { $0.glows = true }]
        {
            var x = SoundEffect(text: "The Last Ferry", center: .zero)
            change(&x)
            try check(3, "letters like a book's") { $0.pages[0].elements = [.effect(x)] }
        }
        let next = try Self.saved(Comic()).replacingOccurrences(of: "\"formatVersion\" : 1", with: "\"formatVersion\" : 4")
        XCTAssertThrowsError(try ComicPackage.decode(Data(next.utf8))) { XCTAssertTrue($0.localizedDescription.contains("newer version")) }
    }

    func testTheSamePictureIsStoredOnce() {
        let store = AssetStore()
        let a = store.add(TestArt.plain(width: 60, height: 40))
        let b = store.add(TestArt.plain(width: 60, height: 40))
        XCTAssertEqual(a, b)
        XCTAssertEqual(store.ids.count, 1)
        XCTAssertNil(store.add(Data("not a picture".utf8)))
    }

    func testPDFKeepsPagesSizeAndText() throws {
        let (comic, store) = sample()
        let pdf = try XCTUnwrap(PDFDocument(data: Exporter(comic, store: store).pdf(dpi: 100)))
        XCTAssertEqual(pdf.pageCount, 2)
        XCTAssertEqual(pdf.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: comic.size.width, height: comic.size.height))
        XCTAssertTrue(pdf.string?.uppercased().contains("HELLO") ?? false, "lettering stays text: \(pdf.string ?? "nothing")")
        XCTAssertEqual(pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, comic.title)
    }

    func testComicArchivesAreValidZips() throws {
        let (comic, store) = sample()
        let url = folder.appendingPathComponent("D.cbz")
        try Exporter(comic, store: store).cbz(scale: 1).write(to: url)
        let unzip = Process()
        let pipe = Pipe()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-t", url.path]
        unzip.standardOutput = pipe
        try unzip.run()
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0, said)
        XCTAssertTrue(said.contains("001.jpg") && said.contains("002.jpg") && said.contains("ComicInfo.xml"), said)
    }

    func testPagesAreDrawnTheRightWayUp() throws {
        let (comic, store) = sample()
        var one = comic
        one.pages = [Page(root: .panel(Panel(picture: Picture(asset: comic.assetIDs.first!), look: .original)))]
        let image = try XCTUnwrap(Exporter(one, store: store).bitmap(one.pages[0], scale: 1))
        let at = Pixels(image)
        XCTAssertEqual(at[2, 2].map { Int($0) }, [255, 255, 255], "margin is paper")
        XCTAssertGreaterThan(at[200, 60][2], 200, "sky at the top")
        XCTAssertGreaterThan(at[200, image.height - 60][1], at[200, image.height - 60][2], "grass at the bottom")
    }

    func testEveryLookDraws() throws {
        let store = AssetStore()
        let id = store.add(TestArt.plain(width: 640, height: 480))!
        var seen: [Look: Data] = [:]
        for look in Look.allCases {
            let image = Inker.shared.render(
                PictureJob(
                    asset: id, placed: CGRect(x: 0, y: 0, width: 200, height: 150), region: CGRect(x: 0, y: 0, width: 200, height: 150),
                    look: look, scale: 1.5), from: store)
            let drawn = try XCTUnwrap(image, look.name)
            XCTAssertEqual(drawn.width, 300, look.name)
            seen[look] = try XCTUnwrap(Exporter.png(drawn))
        }
        XCTAssertEqual(Set(seen.values).count, Look.allCases.count, "every look is different")
    }

    /// The whole test picture is 200 × 150 points; a region is a part of it.
    private func inked(_ look: Look, strength: Double = 1, region: CGRect = CGRect(x: 0, y: 0, width: 200, height: 150), scale: CGFloat = 2)
        throws -> CGImage
    {
        let store = AssetStore()
        let id = store.add(TestArt.plain(width: 640, height: 480))!
        return try XCTUnwrap(
            Inker.shared.render(
                PictureJob(
                    asset: id, placed: CGRect(x: 0, y: 0, width: 200, height: 150), region: region, look: look, strength: strength,
                    scale: scale), from: store), look.name)
    }

    func testLooksStayPutOnThePage() throws {
        for look in Look.allCases {
            let whole = try Pixels(inked(look))
            XCTAssertEqual(try Pixels(inked(look)).bytes, whole.bytes, "\(look.name) comes out the same every time")
            // Dots, grain and washes belong to the page: another region shows the same ones in the same place.
            let part = try Pixels(inked(look, region: CGRect(x: 40, y: 30, width: 100, height: 90)))
            var off = 0
            for y in stride(from: 0, to: 180, by: 7) {
                for x in stride(from: 0, to: 200, by: 7) {
                    off = max(off, zip(part[x, y], whole[x + 80, y + 60]).map { abs(Int($0) - Int($1)) }.max()!)
                }
            }
            XCTAssertLessThanOrEqual(off, 2, look.name)
        }
        let paint = try Pixels(inked(.storybook))
        let flat = try Pixels(inked(.cartoon))
        func shades(_ p: Pixels) -> Int { Set((0..<120).map { p[20 + $0, 40] }).count }
        XCTAssertGreaterThan(shades(paint), 10, "a plain sky has grain when it is painted")
        XCTAssertLessThan(shades(flat), 4, "and none in a cartoon")
    }

    func testStorybookAndCartoonHoldAtAnyStrengthAndSize() throws {
        func average(_ image: CGImage) -> [Int] {
            let p = Pixels(image)
            let all = p.bytes.count / 4
            return (0..<3).map { c in stride(from: c, to: p.bytes.count, by: 4).reduce(0) { $0 + Int(p.bytes[$1]) } / all }
        }
        for look in [Look.storybook, .cartoon] {
            XCTAssertEqual(
                try Set([0, 0.5, 1, 1.3].map { try Pixels(inked(look, strength: $0)).bytes }).count, 4, "\(look.name) answers to strength")
            let page = try average(inked(look, scale: 1))
            let print = try average(inked(look, scale: 6))
            for (a, b) in zip(page, print) { XCTAssertEqual(a, b, accuracy: 6, "\(look.name) is as dark in print as on screen") }
        }
    }

    func testEveryDrawingStyleHasALook() {
        let looks = Illustrator.Style.allCases.map(\.look)
        XCTAssertFalse(looks.contains(.original))
        XCTAssertEqual(Set(looks).count, looks.count, "no two styles come out the same")
        XCTAssertEqual(Illustrator.Style.storybook.look, .storybook)
        XCTAssertEqual(Illustrator.Style.cartoon.look, .cartoon)
    }
}

struct Pixels {
    var bytes: [UInt8], width: Int
    init(_ image: CGImage) {
        width = image.width
        bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let c = CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    /// Counted from the top left.
    subscript(x: Int, y: Int) -> [UInt8] { Array(bytes[(y * width + x) * 4..<(y * width + x) * 4 + 3]) }
}
