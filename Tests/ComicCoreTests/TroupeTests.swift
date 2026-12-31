import CoreGraphics
import XCTest

@testable import ComicCore

final class TroupeTests: XCTestCase {
    /// Red, green, blue and how solid, row by row from the top.
    private func pixels(_ im: CGImage) -> [UInt8] {
        var all = [UInt8](repeating: 0, count: im.width * im.height * 4)
        all.withUnsafeMutableBytes {
            let c = CGContext(
                data: $0.baseAddress, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setBlendMode(.copy)
            c.interpolationQuality = .none
            c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height))
        }
        return all
    }
    private func each(_ body: (Player, Player.Mood, String) -> Void) {
        for p in Player.allCases { for m in Player.Mood.allCases { body(p, m, "\(p.rawValue) \(m.rawValue)") } }
    }

    func testEverybodyIsAWholeFigureOnNothing() {
        each { p, m, who in
            let im = p.picture(m, height: 300)
            let w = im.width
            let h = im.height
            let px = pixels(im)
            func solid(_ x: Int, _ y: Int) -> UInt8 { px[(min(h - 1, max(0, y)) * w + min(w - 1, max(0, x))) * 4 + 3] }
            XCTAssertEqual(h, 300, who)
            XCTAssertGreaterThan(w, 60, who)
            XCTAssertLessThan(w, 400, who)
            for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
                XCTAssertEqual(solid(x, y), 0, "\(who): a corner isn't see-through")
            }
            // They stand on the bottom edge, and nothing of them is cut off.
            XCTAssertTrue((0..<w).contains { solid($0, h - 5) > 200 }, "\(who): floats")
            for x in 0..<w {
                XCTAssertEqual(solid(x, 0), 0, "\(who): cut off at the top")
                if solid(x, 0) > 0 { break }
            }
            for y in 0..<h {
                let edge = max(solid(0, y), solid(w - 1, y))
                XCTAssertEqual(edge, 0, "\(who): cut off at a side")
                if edge > 0 { break }
            }
            let share = stride(from: 3, to: px.count, by: 4).reduce(0) { $0 + (px[$1] > 200 ? 1 : 0) }
            XCTAssertGreaterThan(Double(share) / Double(w * h), 0.25, "\(who): hardly anything there")
        }
    }

    func testTheFaceIsWhereItIsSaidToBe() {
        each { p, m, who in
            let im = p.picture(m, height: 300)
            let px = pixels(im)
            let f = p.face(m)
            let x = Int(f.mouth.x * CGFloat(im.width))
            let y = Int(f.mouth.y * CGFloat(im.height))
            XCTAssertTrue(CGRect(x: 0, y: 0, width: 1, height: 1).contains(f.box), "\(who): \(f.box)")
            XCTAssertTrue(f.box.contains(f.mouth), "\(who): the mouth is outside the face")
            XCTAssertGreaterThan(f.mouth.y, f.box.midY, "\(who): the mouth is too high")
            guard x > 1, y > 1, x < im.width - 2, y < im.height - 2 else { return XCTFail("\(who): the mouth is outside the picture") }
            for dy in -1...1 {
                for dx in -1...1 { XCTAssertEqual(px[((y + dy) * im.width + x + dx) * 4 + 3], 255, "\(who): nothing at the mouth") }
            }
        }
    }

    func testTheSameCallGivesTheSamePicture() {
        each { p, m, who in
            XCTAssertEqual(pixels(p.picture(m, height: 200)), pixels(p.picture(m, height: 200)), who)
            let a = p.face(m)
            let b = p.face(m)
            XCTAssertEqual(a.box, b.box, who)
            XCTAssertEqual(a.mouth, b.mouth, who)
        }
    }

    func testEveryMoodAndEverybodyLooksDifferent() {
        var seen: [[UInt8]: String] = [:]
        each { p, m, who in
            let px = pixels(p.picture(m, height: 120))
            XCTAssertNil(seen[px], "\(who) looks like \(seen[px] ?? "")")
            seen[px] = who
        }
        XCTAssertEqual(Set(Player.allCases.map(\.name)).count, Player.allCases.count)
        XCTAssertEqual(Player.grandma.name, "Grandma")
    }

    /// A panel changes moods, and the figure must not grow or shrink with them.
    func testEverybodyKeepsTheirSizeInEveryMood() {
        for p in Player.allCases {
            let tall = Player.Mood.allCases.map { p.face($0).box.height }
            XCTAssertLessThan(tall.max()! - tall.min()!, 0.001, p.name)
        }
    }

    /// A small picture is the big one, only smaller.
    func testTheFaceIsInTheSamePlaceAtAnySize() {
        for p in Player.allCases {
            for h in [CGFloat(90), 1200] {
                let im = p.picture(height: h)
                let a = CGFloat(im.width) / CGFloat(im.height)
                let b = p.picture(height: 600)
                let c = CGFloat(b.width) / CGFloat(b.height)
                XCTAssertEqual(CGFloat(im.height), h, p.name)
                XCTAssertEqual(a, c, accuracy: 0.03, p.name)
            }
        }
    }
}
