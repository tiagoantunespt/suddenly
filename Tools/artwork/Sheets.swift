import ComicCore
import CoreGraphics
import Foundation

/// Contact sheets of the drawn places and covers, to look at after a change.
enum Sheets {
    static func run(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, size) in [
            ("square", CGSize(width: 200, height: 200)), ("wide", CGSize(width: 430, height: 170)),
            ("tall", CGSize(width: 150, height: 290)),
        ] {
            for night in [false, true] {
                try save(
                    Place.allCases.map { $0.picture(size, night: night, seed: 1) }, name == "wide" ? 3 : name == "tall" ? 6 : 4, folder,
                    "places-\(name)-\(night ? "night" : "day")")
            }
        }
        for (name, size, columns) in [
            ("smallest", CGSize(width: 110, height: 110), 6), ("strip", CGSize(width: 352, height: 110), 3),
            ("sliver", CGSize(width: 110, height: 244), 12), ("page", CGSize(width: 450, height: 700), 6),
        ] {
            try save(Place.allCases.map { $0.picture(size, seed: 7) }, columns, folder, "places-\(name)")
        }
        try save(
            [Place.home, .street, .park, .classroom].flatMap { p in
                (1...4).map { p.picture(CGSize(width: 220, height: 180), seed: UInt64($0)) }
            }, 4, folder, "places-seeds")
        for night in [false, true] {
            try save(
                Place.allCases.map { inFront($0, CGSize(width: 230, height: 230), night) }, 4, folder,
                "places-people-\(night ? "night" : "day")")
        }
        for cover in Cover.allCases {
            try Exporter.png(cover.picture(CGSize(width: 460, height: 660), scale: 2))!.write(
                to: folder.appendingPathComponent("cover-\(cover.rawValue).png"))
        }
        try save(Cover.allCases.map { $0.picture(CGSize(width: 156, height: 104)) }, 3, folder, "covers-cards")
        try save(
            [CGSize(width: 200, height: 200), CGSize(width: 320, height: 130)].flatMap { size in Cover.allCases.map { $0.picture(size) } },
            9, folder, "covers-odd")
        try save(Cover.allCases.map { $0.picture(CGSize(width: 460, height: 660), scale: 1) }, 5, folder, "covers-posters")
    }

    /// People cut out with a white edge, the way photos are.
    static func inFront(_ place: Place, _ size: CGSize, _ night: Bool) -> CGImage {
        let back = place.picture(size, night: night, seed: 3)
        let actors = Place.actors(size)
        let r = CGRect(x: 0, y: 0, width: back.width, height: back.height)
        let c = context(back.width, back.height)
        c.draw(back, in: r)
        let edge = context(back.width, back.height)
        edge.draw(actors, in: r)
        edge.setBlendMode(.sourceIn)
        edge.setFillColor(CGColor(gray: 1, alpha: 1))
        edge.fill(r)
        let white = edge.makeImage()!
        for k in 0..<24 {
            let a = CGFloat(k) / 24 * 2 * .pi
            c.draw(white, in: r.offsetBy(dx: cos(a) * 8, dy: sin(a) * 8))
        }
        c.draw(actors, in: r)
        return c.makeImage()!
    }

    static func context(_ w: Int, _ h: Int) -> CGContext {
        CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    static func save(_ all: [CGImage], _ columns: Int, _ folder: URL, _ name: String) throws {
        let gap = 24
        let rows = stride(from: 0, to: all.count, by: columns).map { Array(all[$0..<min(all.count, $0 + columns)]) }
        let wide = (0..<columns).map { k in rows.compactMap { $0.indices.contains(k) ? $0[k].width : nil }.max() ?? 0 }
        let high = rows.map { $0.map(\.height).max()! }
        let c = context(wide.reduce(gap) { $0 + $1 + gap }, high.reduce(gap) { $0 + $1 + gap })
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        var y = c.height - gap
        for (r, row) in rows.enumerated() {
            var x = gap
            for (k, i) in row.enumerated() {
                let box = CGRect(x: x, y: y - i.height, width: i.width, height: i.height)
                c.draw(i, in: box)
                c.setStrokeColor(Ink.black.cgColor)
                c.setLineWidth(5)
                c.stroke(box)
                x += wide[k] + gap
            }
            y -= high[r] + gap
        }
        let file = folder.appendingPathComponent(name + ".png")
        try Exporter.png(c.makeImage()!)!.write(to: file)
        print(file.path)
    }
}
